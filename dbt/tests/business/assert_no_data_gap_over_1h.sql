{{ config(severity='warn') }}
-- Continuité des séries : alerte si une station n'a rien transmis pendant plus d'1 h
-- (les stations WU émettent toutes les 5 min). En "warn" : un trou n'est pas une
-- donnée fausse, mais les Data Scientists doivent en être informés.
with ordered as (
    select
        station_key,
        observed_at_utc,
        lag(observed_at_utc) over (partition by station_key order by observed_at_utc) as previous_at
    from {{ ref('fct_weather_observations') }}
)
select station_key, previous_at, observed_at_utc, observed_at_utc - previous_at as gap
from ordered
where observed_at_utc - previous_at > interval '1 hour'
