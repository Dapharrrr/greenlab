with source as (

    select * from {{ source('raw', 'wu_observations') }}

),

parsed as (

    select
        -- weather_underground/ILAMAD25/2024-10-01.xlsx -> station + date
        split_part(_ab_source_file_url, '/', 2)                                as station_id,
        to_date(split_part(split_part(_ab_source_file_url, '/', 3), '.', 1), 'YYYY-MM-DD')
                                                                               as observation_date,
        "Time"::time                                                           as observation_time_local,

        {{ parse_measure('"Temperature"') }}                                   as temperature_f,
        {{ parse_measure('"Dew_Point"') }}                                     as dew_point_f,
        {{ parse_measure('"Humidity"') }}                                      as humidity_pct,
        nullif(trim("Wind"), '')                                               as wind_direction,
        {{ parse_measure('"Speed"') }}                                         as wind_speed_mph,
        {{ parse_measure('"Gust"') }}                                          as wind_gust_mph,
        {{ parse_measure('"Pressure"') }}                                      as pressure_inhg,
        {{ parse_measure('"Precip__Rate_"') }}                                 as precip_rate_in_h,
        {{ parse_measure('"Precip__Accum_"') }}                                as precip_accum_in,
        "UV"::numeric                                                          as uv_index,
        {{ parse_measure('"Solar"') }}                                         as solar_radiation_wm2,

        _ab_source_file_url                                                    as source_file,
        _airbyte_raw_id                                                        as airbyte_raw_id,
        _airbyte_extracted_at                                                  as loaded_at

    from source
    where "Time" is not null  -- ligne vide sous l'en-tête de chaque export

),

deduplicated as (

    select
        *,
        row_number() over (
            partition by station_id, observation_date, observation_time_local
            order by loaded_at desc, airbyte_raw_id
        ) as row_num
    from parsed

)

select
    d.station_id,
    'weather_underground'::varchar                                     as source_network,
    (d.observation_date + d.observation_time_local)                    as observed_at_local,
    ((d.observation_date + d.observation_time_local) at time zone s.timezone)
                                                                       as observed_at_utc,

    {{ fahrenheit_to_celsius('d.temperature_f') }}                     as temperature_c,
    {{ fahrenheit_to_celsius('d.dew_point_f') }}                       as dew_point_c,
    d.humidity_pct,
    d.wind_direction                                                   as wind_direction_compass,
    {{ compass_to_degrees('d.wind_direction') }}                       as wind_direction_deg,
    {{ mph_to_kmh('d.wind_speed_mph') }}                               as wind_speed_kmh,
    {{ mph_to_kmh('d.wind_gust_mph') }}                                as wind_gust_kmh,
    {{ inhg_to_hpa('d.pressure_inhg') }}                               as pressure_hpa,
    {{ inch_to_mm('d.precip_rate_in_h') }}                             as precip_rate_mm_h,
    {{ inch_to_mm('d.precip_accum_in') }}                              as precip_accum_mm,
    d.uv_index,
    d.solar_radiation_wm2,

    d.source_file,
    d.airbyte_raw_id,
    d.loaded_at

from deduplicated d
join {{ ref('wu_station_metadata') }} s using (station_id)
where d.row_num = 1
