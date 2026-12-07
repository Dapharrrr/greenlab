{#- Reporting qualité : 1 ligne par station et par jour.
    Sert au suivi quotidien et au livrable "reporting qualité / accessibilité". -#}
with obs as (
    select
        f.*,
        s.station_id,
        s.station_name,
        s.observation_interval_min,
        f.observed_at_utc - lag(f.observed_at_utc) over (
            partition by f.station_key order by f.observed_at_utc
        ) as gap_since_previous
    from {{ ref('fct_weather_observations') }} f
    join {{ ref('dim_weather_stations') }} s using (station_key)
),

daily as (
    select
        station_key,
        station_id,
        station_name,
        source_network,
        date_key,
        max(observation_interval_min)                              as interval_min,
        count(*)                                                   as nb_observations,
        min(observed_at_local)                                     as first_observation_local,
        max(observed_at_local)                                     as last_observation_local,
        max(gap_since_previous)                                    as max_gap,
        count(*) filter (where temperature_c is null)              as nb_missing_temperature,
        count(*) filter (where humidity_pct is null)               as nb_missing_humidity,
        count(*) filter (where pressure_hpa is null)               as nb_missing_pressure,
        count(*) filter (where wind_speed_kmh is null)             as nb_missing_wind_speed,
        count(*) filter (where wind_direction_compass is null)     as nb_missing_wind_direction,
        count(*) filter (where precip_rate_mm_h is null)           as nb_missing_precipitation,
        max(loaded_at)                                             as last_loaded_at
    from obs
    group by 1, 2, 3, 4, 5
),

bounded as (
    -- Fenêtre où des relevés sont attendus : la journée, bornée par le début et la fin
    -- de la série de la station (fichier commencé en cours de journée, export partiel…).
    select
        d.*,
        dd.date_day,
        greatest(dd.date_day::timestamp, min(d.first_observation_local) over w) as window_start,
        least(dd.date_day::timestamp + interval '1 day' - interval '1 second',
              max(d.last_observation_local) over w)                               as window_end
    from daily d
    join {{ ref('dim_date') }} dd using (date_key)
    window w as (partition by d.station_key)
)

select
    station_key, station_id, station_name, source_network, date_key, date_day, interval_min,
    nb_observations,
    expected.nb_expected,
    round(100.0 * nb_observations / nullif(expected.nb_expected, 0), 1)  as completeness_pct,
    first_observation_local, last_observation_local, max_gap,
    nb_missing_temperature, nb_missing_humidity, nb_missing_pressure,
    nb_missing_wind_speed, nb_missing_wind_direction, nb_missing_precipitation,
    last_loaded_at
from bounded
cross join lateral (
    select (floor(extract(epoch from (window_end - window_start)) / 60 / interval_min) + 1)::integer
           as nb_expected
) expected
