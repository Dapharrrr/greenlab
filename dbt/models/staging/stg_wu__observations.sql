{#- 1 table RAW par station (1 fichier JSON chacune) : identifiant WU -> table. -#}
{%- set stations = {'IICHTE19': 'wu_iichte19', 'ILAMAD25': 'wu_ilamad25'} -%}

-- 1 colonne par jour dans RAW ("_011024" = 01/10/2024) : c'est la seule information de date.
-- to_jsonb + jsonb_each prend toutes les colonnes de jour, y compris celles ajoutées plus tard.
with days as (

    {% for station_id, table in stations.items() -%}
    select
        '{{ station_id }}'::varchar     as station_id,
        ltrim(col.name, '_')            as day_code,
        col.readings,
        src._airbyte_raw_id             as airbyte_raw_id,
        src._airbyte_extracted_at       as loaded_at
    from {{ source('raw', table) }} src
    cross join lateral jsonb_each(to_jsonb(src)) as col(name, readings)
    where col.name ~ '^_?[0-9]{6}$'
      and jsonb_typeof(col.readings) = 'array'
    {% if not loop.last %}union all{% endif %}
    {% endfor %}
),

-- Typage et dédoublonnage en une seule étape : "distinct on" garde une ligne par station et
-- horodatage, celle de l'extraction la plus récente (cf. order by).
parsed as (

    select distinct on (station_id, observation_date, observation_time_local)
        station_id,
        to_date(day_code, 'DDMMYY')                               as observation_date,
        (r->>'Time')::time                                        as observation_time_local,

        {{ parse_measure("r->>'Temperature'") }}                  as temperature_f,
        {{ parse_measure("r->>'Dew Point'") }}                    as dew_point_f,
        {{ parse_measure("r->>'Humidity'") }}                     as humidity_pct,
        nullif(trim(r->>'Wind'), '')                              as wind_direction,
        {{ parse_measure("r->>'Speed'") }}                        as wind_speed_mph,
        {{ parse_measure("r->>'Gust'") }}                         as wind_gust_mph,
        {{ parse_measure("r->>'Pressure'") }}                     as pressure_inhg,
        {{ parse_measure("r->>'Precip. Rate.'") }}                as precip_rate_in_h,
        {{ parse_measure("r->>'Precip. Accum.'") }}               as precip_accum_in,
        (r->>'UV')::numeric                                       as uv_index,
        {{ parse_measure("r->>'Solar'") }}                        as solar_radiation_wm2,

        'weather_underground:' || station_id || ':' || day_code   as source_file,
        airbyte_raw_id,
        loaded_at
    from days
    cross join lateral jsonb_array_elements(readings) as rec(r)
    where r->>'Time' is not null
    order by station_id, observation_date, observation_time_local, loaded_at desc, airbyte_raw_id

)

select
    d.station_id,
    'weather_underground'::varchar                                     as source_network,
    (d.observation_date + d.observation_time_local)                    as observed_at_local,
    ((d.observation_date + d.observation_time_local) at time zone s.timezone)
                                                                       as observed_at_utc,

    {{ fahrenheit_to_celsius('d.temperature_f') }}                     as temperature_c,
    {{ fahrenheit_to_celsius('d.dew_point_f') }}                       as dew_point_c,
    d.humidity_pct,
    d.wind_direction                                                   as wind_direction_compass,
    {{ compass_to_degrees('d.wind_direction') }}                       as wind_direction_deg,
    {{ mph_to_kmh('d.wind_speed_mph') }}                               as wind_speed_kmh,
    {{ mph_to_kmh('d.wind_gust_mph') }}                                as wind_gust_kmh,
    {{ inhg_to_hpa('d.pressure_inhg') }}                               as pressure_hpa,
    {{ inch_to_mm('d.precip_rate_in_h') }}                             as precip_rate_mm_h,
    {{ inch_to_mm('d.precip_accum_in') }}                              as precip_accum_mm,
    d.uv_index,
    d.solar_radiation_wm2,

    d.source_file,
    d.airbyte_raw_id,
    d.loaded_at

from parsed d
join {{ ref('wu_station_metadata') }} s using (station_id)
