-- Une rafale est un maximum : elle ne peut pas être inférieure au vent moyen.
select observation_key, station_key, observed_at_utc, wind_speed_kmh, wind_gust_kmh
from {{ ref('fct_weather_observations') }}
where wind_gust_kmh < wind_speed_kmh
