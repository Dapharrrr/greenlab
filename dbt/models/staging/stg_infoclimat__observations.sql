with source as (

    select * from {{ source('raw', 'infoclimat_observations') }}

),

-- hourly = {"07015": [ {...}, ... ], "00052": [...], "_params": [...]}
records as (

    select
        src._airbyte_raw_id         as airbyte_raw_id,
        src._airbyte_extracted_at   as loaded_at,
        rec.value                   as r
    from source src
    cross join lateral jsonb_each(src.hourly)              as stn(station_key, readings)
    cross join lateral jsonb_array_elements(stn.readings)  as rec(value)
    where stn.station_key not like '\_%'          -- ignore la clé technique _params
      and jsonb_typeof(rec.value) = 'object'

),

typed as (

    select
        r->>'id_station'                                        as station_id,
        ((r->>'dh_utc')::timestamp at time zone 'UTC')          as observed_at_utc,
        {{ json_num("r->>'temperature'") }}                     as temperature_c,
        {{ json_num("r->>'point_de_rosee'") }}                  as dew_point_c,
        {{ json_num("r->>'humidite'") }}                        as humidity_pct,
        {{ json_num("r->>'vent_direction'") }}                  as wind_direction_deg,
        {{ json_num("r->>'vent_moyen'") }}                      as wind_speed_kmh,
        {{ json_num("r->>'vent_rafales'") }}                    as wind_gust_kmh,
        {{ json_num("r->>'pression'") }}                        as pressure_hpa,
        {{ json_num("r->>'pluie_1h'") }}                        as precip_1h_mm,
        {{ json_num("r->>'pluie_3h'") }}                        as precip_3h_mm,
        {{ json_num("r->>'visibilite'") }}                      as visibility_m,
        {{ json_num("r->>'neige_au_sol'") }}                    as snow_depth_cm,
        {{ json_num("r->>'nebulosite'") }}                      as cloud_cover_octas,
        {{ json_num("r->>'temps_omm'") }}                       as weather_code_wmo,
        airbyte_raw_id,
        loaded_at
    from records

),

deduplicated as (

    select
        *,
        row_number() over (
            partition by station_id, observed_at_utc
            order by loaded_at desc, airbyte_raw_id
        ) as row_num
    from typed

)

select
    station_id,
    'infoclimat'::varchar                                   as source_network,
    (observed_at_utc at time zone 'Europe/Paris')           as observed_at_local,
    observed_at_utc,
    temperature_c,
    dew_point_c,
    humidity_pct,
    {{ degrees_to_compass('wind_direction_deg') }}          as wind_direction_compass,
    wind_direction_deg,
    wind_speed_kmh,
    wind_gust_kmh,
    pressure_hpa,
    precip_1h_mm,
    precip_3h_mm,
    visibility_m,
    snow_depth_cm,
    cloud_cover_octas,
    weather_code_wmo,
    'infoclimat:' || airbyte_raw_id                        as source_file,
    airbyte_raw_id,
    loaded_at
from deduplicated
where row_num = 1
