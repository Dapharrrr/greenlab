{#- Index (étape 3). Déjà créés par les contraintes du contrat (_marts.yml) :
      - PK observation_key
      - UNIQUE (station_key, observed_at_utc) : sert aussi les filtres "une station sur une période"
    Ajoutés ici, uniquement pour les accès fréquents non couverts :
      - date_key        : jointure / filtre avec dim_date (agrégats journaliers)
      - observed_at_utc : filtre sur une période toutes stations confondues -#}
{{ config(
    indexes=[
        {'columns': ['date_key']},
        {'columns': ['observed_at_utc']}
    ]
) }}

select
    {{ dbt_utils.generate_surrogate_key(['o.source_network', 'o.station_id', 'o.observed_at_utc']) }}::varchar(32)
                                               as observation_key,
    s.station_key::varchar(32)                 as station_key,
    to_char(o.observed_at_local, 'YYYYMMDD')::integer
                                               as date_key,
    o.observed_at_utc::timestamptz             as observed_at_utc,
    o.observed_at_local::timestamp             as observed_at_local,
    extract(hour from o.observed_at_local)::smallint
                                               as hour_local,

    o.temperature_c::numeric(5,2)              as temperature_c,
    o.dew_point_c::numeric(5,2)                as dew_point_c,
    o.humidity_pct::numeric(5,2)               as humidity_pct,
    o.wind_direction_compass::varchar(5)       as wind_direction_compass,
    o.wind_direction_deg::numeric(5,1)         as wind_direction_deg,
    o.wind_speed_kmh::numeric(6,2)             as wind_speed_kmh,
    o.wind_gust_kmh::numeric(6,2)              as wind_gust_kmh,
    o.pressure_hpa::numeric(6,2)               as pressure_hpa,
    o.precip_rate_mm_h::numeric(6,2)           as precip_rate_mm_h,
    o.precip_accum_mm::numeric(6,2)            as precip_accum_mm,
    o.precip_1h_mm::numeric(6,2)               as precip_1h_mm,
    o.precip_3h_mm::numeric(6,2)               as precip_3h_mm,
    o.uv_index::numeric(4,1)                   as uv_index,
    o.solar_radiation_wm2::numeric(7,2)        as solar_radiation_wm2,
    o.visibility_m::integer                    as visibility_m,
    o.snow_depth_cm::numeric(5,1)              as snow_depth_cm,
    o.cloud_cover_octas::smallint              as cloud_cover_octas,
    o.weather_code_wmo::smallint               as weather_code_wmo,

    o.source_network::varchar(30)              as source_network,
    o.source_file::varchar(255)                as source_file,
    o.loaded_at::timestamptz                   as loaded_at
from {{ ref('int_weather__observations_unioned') }} o
join {{ ref('dim_weather_stations') }} s
    on s.station_id = o.station_id
   and s.source_network = o.source_network
