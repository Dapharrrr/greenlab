-- Aucun relevé ne peut être daté après son chargement dans l'entrepôt.
select observation_key, observed_at_utc, loaded_at
from {{ ref('fct_weather_observations') }}
where observed_at_utc > loaded_at
