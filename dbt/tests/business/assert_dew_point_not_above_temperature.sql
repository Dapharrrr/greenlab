-- Règle physique : le point de rosée ne peut pas dépasser la température de l'air
-- (tolérance 0,5 °C pour l'arrondi des capteurs et des conversions °F -> °C).
select observation_key, station_key, observed_at_utc, temperature_c, dew_point_c
from {{ ref('fct_weather_observations') }}
where dew_point_c > temperature_c + 0.5
