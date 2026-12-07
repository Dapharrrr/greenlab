{#- Unifie les relevés de tous les réseaux dans un format et des unités communs.
    Une mesure qu'un réseau ne fournit pas est mise à NULL (aucune valeur inventée) :
      - WU seul        : uv_index, solar_radiation_wm2, precip_rate_mm_h, precip_accum_mm
      - InfoClimat seul: precip_1h_mm, precip_3h_mm, visibility_m, snow_depth_cm,
                         cloud_cover_octas, weather_code_wmo -#}
{%- set common = ['station_id', 'source_network', 'observed_at_local', 'observed_at_utc',
                  'temperature_c', 'dew_point_c', 'humidity_pct',
                  'wind_direction_compass', 'wind_direction_deg', 'wind_speed_kmh', 'wind_gust_kmh',
                  'pressure_hpa'] -%}
{%- set wu_only = ['precip_rate_mm_h', 'precip_accum_mm', 'uv_index', 'solar_radiation_wm2'] -%}
{%- set ic_only = ['precip_1h_mm', 'precip_3h_mm', 'visibility_m', 'snow_depth_cm',
                   'cloud_cover_octas', 'weather_code_wmo'] -%}

select
    {{ common | join(',\n    ') }},
    {%- for c in wu_only %}
    {{ c }},
    {%- endfor %}
    {%- for c in ic_only %}
    null::numeric as {{ c }},
    {%- endfor %}
    source_file,
    loaded_at
from {{ ref('stg_wu__observations') }}

union all

select
    {{ common | join(',\n    ') }},
    {%- for c in wu_only %}
    null::numeric as {{ c }},
    {%- endfor %}
    {%- for c in ic_only %}
    {{ c }},
    {%- endfor %}
    source_file,
    loaded_at
from {{ ref('stg_infoclimat__observations') }}
