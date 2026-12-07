{#- Conversions d'unités US -> SI, appliquées en staging. -#}

{#- "56.8 °F" -> 56.8 : garde la partie numérique d'une valeur texte suivie de son unité. -#}
{% macro parse_measure(column) -%}
    nullif(regexp_replace({{ column }}, '[^0-9.\-]', '', 'g'), '')::numeric
{%- endmacro %}

{% macro fahrenheit_to_celsius(expr) -%}
    round((({{ expr }}) - 32) * 5.0 / 9.0, 2)
{%- endmacro %}

{% macro mph_to_kmh(expr) -%}
    round(({{ expr }}) * 1.609344, 2)
{%- endmacro %}

{% macro inhg_to_hpa(expr) -%}
    round(({{ expr }}) * 33.8638866667, 2)
{%- endmacro %}

{% macro inch_to_mm(expr) -%}
    round(({{ expr }}) * 25.4, 2)
{%- endmacro %}

{#- Rose des vents (16 secteurs, libellés WU) -> degrés. NULL = direction non transmise (souvent vent faible et variable). -#}
{% macro compass_to_degrees(column) -%}
    case {{ column }}
        when 'North' then 0     when 'NNE' then 22.5  when 'NE' then 45    when 'ENE' then 67.5
        when 'East'  then 90    when 'ESE' then 112.5 when 'SE' then 135   when 'SSE' then 157.5
        when 'South' then 180   when 'SSW' then 202.5 when 'SW' then 225   when 'WSW' then 247.5
        when 'West'  then 270   when 'WNW' then 292.5 when 'NW' then 315   when 'NNW' then 337.5
    end
{%- endmacro %}

{#- Degrés -> rose des vents 16 secteurs (libellés alignés sur ceux de WU). -#}
{% macro degrees_to_compass(column) -%}
    case
        when {{ column }} is null then null
        else (array['North','NNE','NE','ENE','East','ESE','SE','SSE',
                    'South','SSW','SW','WSW','West','WNW','NW','NNW'])
             [ (floor((({{ column }})::numeric % 360 + 11.25) / 22.5)::int % 16) + 1 ]
    end
{%- endmacro %}

{#- Texte JSON -> numérique ; chaîne vide = NULL. -#}
{% macro json_num(expr) -%}
    nullif(trim({{ expr }}), '')::numeric
{%- endmacro %}
