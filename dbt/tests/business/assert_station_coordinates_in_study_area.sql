-- Les stations doivent se situer dans la zone d'étude (Hauts-de-France / Flandre belge).
select station_key, station_name, latitude, longitude
from {{ ref('dim_weather_stations') }}
where latitude not between 49.9 and 51.6
   or longitude not between 1.5 and 4.5
