-- Dépliage du JSON, typage et dédoublonnage en une seule étape : "distinct on" garde une ligne
-- par station et horodatage, celle de l'extraction la plus récente (cf. order by).
-- hourly = {"07015": [ {...}, ... ], "00052": [...], "_params": [...]}
with readings as (

    select distinct on (station_id, observed_at_utc)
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
        src._airbyte_raw_id                                     as airbyte_raw_id,
        src._airbyte_extracted_at                               as loaded_at
    from {{ source('raw', 'infoclimat_observations') }} src
    cross join lateral jsonb_each(src.hourly)              as stn(station_key, records)
    cross join lateral jsonb_array_elements(stn.records)   as rec(r)
    where stn.station_key not like '\_%'          -- ignore la clé technique _params
      and jsonb_typeof(r) = 'object'
    order by station_id, observed_at_utc, loaded_at desc, airbyte_raw_id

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
from readings
