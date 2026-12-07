select
    station_id::varchar(20)                                        as station_id,
    'weather_underground'::varchar                                 as source_network,
    station_name,
    'amateur'::varchar                                             as station_type,
    'pws'::varchar                                                 as network_station_type,  -- Personal Weather Station
    latitude,
    longitude,
    elevation_m,
    city,
    nullif(state, '')                                              as state,
    country_code,
    timezone,
    hardware,
    software,
    observation_interval_min,
    null::varchar                                                  as license,
    'Weather Underground'::varchar                                 as data_provider,
    null::varchar                                                  as license_url,
    'https://www.wunderground.com/dashboard/pws/' || station_id    as metadata_url
from {{ ref('wu_station_metadata') }}
