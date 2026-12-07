{#- Calendrier couvrant toute la période observée (bornes calculées sur les données). -#}
with bounds as (
    select min(observed_at_local)::date as d_min, max(observed_at_local)::date as d_max
    from {{ ref('int_weather__observations_unioned') }}
),

days as (
    select generate_series(d_min, d_max, interval '1 day')::date as date_day from bounds
)

select
    to_char(date_day, 'YYYYMMDD')::integer             as date_key,
    date_day::date                                     as date_day,
    extract(year from date_day)::smallint              as year,
    extract(quarter from date_day)::smallint           as quarter,
    extract(month from date_day)::smallint             as month,
    trim(to_char(date_day, 'TMMonth'))::varchar(20)    as month_name,
    extract(week from date_day)::smallint              as iso_week,
    extract(day from date_day)::smallint               as day_of_month,
    extract(isodow from date_day)::smallint            as iso_day_of_week,
    trim(to_char(date_day, 'TMDay'))::varchar(20)      as day_name,
    (extract(isodow from date_day) >= 6)::boolean      as is_weekend,
    (case
        when extract(month from date_day) in (12, 1, 2) then 'hiver'
        when extract(month from date_day) in (3, 4, 5)  then 'printemps'
        when extract(month from date_day) in (6, 7, 8)  then 'été'
        else 'automne'
    end)::varchar(10)                                  as season
from days
