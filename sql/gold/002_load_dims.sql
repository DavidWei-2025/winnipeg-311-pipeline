-- Rebuild the dimension tables from Silver.

TRUNCATE gold.dim_date, gold.dim_service, gold.dim_channel, gold.dim_location;

INSERT INTO gold.dim_date
SELECT to_char(d, 'YYYYMMDD')::integer,
       d,
       extract(year FROM d)::integer,
       extract(quarter FROM d)::integer,
       extract(month FROM d)::integer,
       to_char(d, 'Mon'),
       date_trunc('month', d)::date,
       extract(week FROM d)::integer,
       extract(isodow FROM d)::integer,
       to_char(d, 'Dy'),
       extract(isodow FROM d) IN (6, 7),
       -- Winter season runs from November to April and is named after both years
       CASE
           WHEN extract(month FROM d) >= 11
               THEN extract(year FROM d)::text || '-' || to_char(d + interval '1 year', 'YY')
           WHEN extract(month FROM d) <= 4
               THEN extract(year FROM d - interval '1 year')::text || '-' || to_char(d, 'YY')
       END
FROM generate_series(
         date '2019-01-01',
         (date_trunc('year', now()) + interval '2 years' - interval '1 day')::date,
         interval '1 day'
     ) AS g(day)
CROSS JOIN LATERAL (SELECT g.day::date AS d) x;

INSERT INTO gold.dim_service
SELECT row_number() OVER (ORDER BY reason, type_clean),
       reason, type_clean, service_group, request_kind, is_winter, winter_group
FROM silver.type_map;

INSERT INTO gold.dim_channel
SELECT row_number() OVER (ORDER BY channel_type),
       channel_type, channel_group
FROM silver.channel_map;

INSERT INTO gold.dim_location
SELECT row_number() OVER (ORDER BY neighbourhood, ward),
       neighbourhood, ward
FROM (
    SELECT DISTINCT coalesce(neighbourhood, 'Unknown') AS neighbourhood,
                    coalesce(ward, 'Unknown')          AS ward
    FROM silver.cases
) l;
