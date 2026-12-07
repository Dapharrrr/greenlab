{%- set sources = [ref('stg_wu__stations'), ref('stg_infoclimat__stations')] -%}
{%- set cols = ['station_id', 'source_network', 'station_name', 'station_type', 'network_station_type',
                'latitude', 'longitude', 'elevation_m', 'city', 'state', 'country_code', 'timezone',
                'hardware', 'software', 'observation_interval_min',
                'license', 'data_provider', 'license_url', 'metadata_url'] -%}

{% for src in sources %}
select {{ cols | join(', ') }}
from {{ src }}
{% if not loop.last %}union all{% endif %}
{% endfor %}
