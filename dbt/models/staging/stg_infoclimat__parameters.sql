-- Dictionnaire des paramètres InfoClimat ("metadata" : "libellé,unité"), conservé
-- pour documenter les unités d'origine.
with latest as (
    select metadata
    from {{ source('raw', 'infoclimat_observations') }}
    order by _airbyte_extracted_at desc
    limit 1
)

select
    m.key                                           as parameter_code,
    split_part(m.value #>> '{}', ',', 1)            as parameter_label,
    nullif(substr(m.value #>> '{}', length(split_part(m.value #>> '{}', ',', 1)) + 2), '')
                                                    as unit
from latest
cross join lateral jsonb_each(latest.metadata) as m
