-- Métadonnées des stations InfoClimat, extraites du dernier fichier chargé.
with latest as (

    select stations
    from {{ source('raw', 'infoclimat_observations') }}
    order by _airbyte_extracted_at desc
    limit 1

)

select
    (s->>'id')::varchar(20)                             as station_id,
    'infoclimat'::varchar                               as source_network,
    s->>'name'                                          as station_name,
    case s->>'type'
        when 'synop' then 'officielle'                  -- station synoptique Météo-France
        else 'semi-professionnelle'
    end::varchar                                        as station_type,
    s->>'type'                                          as network_station_type,
    (s->>'latitude')::numeric                           as latitude,
    (s->>'longitude')::numeric                          as longitude,
    (s->>'elevation')::numeric                          as elevation_m,
    s->>'name'                                          as city,
    null::varchar                                       as state,
    'FR'::varchar                                       as country_code,
    'Europe/Paris'::varchar                             as timezone,
    null::varchar                                       as hardware,
    null::varchar                                       as software,
    case s->>'type' when 'synop' then 60 else 10 end    as observation_interval_min,
    s->'license'->>'license'                            as license,
    s->'license'->>'source'                             as data_provider,
    s->'license'->>'url'                                as license_url,
    s->'license'->>'metadonnees'                        as metadata_url
from latest
cross join lateral jsonb_array_elements(latest.stations) as st(s)
