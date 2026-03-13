-- SQLite-compatible SQL for DBeaver
-- Returns only repeated-measurement patients (record_id with >1 visit)
-- Includes exact day gaps and full visit dates.

WITH base AS (
    SELECT
        record_id,
        date(vis_01_dt) AS visit_date,
        sessions_pkey
    FROM ACE_combined_202603121505
    WHERE vis_01_dt IS NOT NULL
),
ordered AS (
    SELECT
        record_id,
        visit_date,
        sessions_pkey,
        ROW_NUMBER() OVER (
            PARTITION BY record_id
            ORDER BY visit_date, sessions_pkey
        ) AS visit_number,
        LEAD(visit_date) OVER (
            PARTITION BY record_id
            ORDER BY visit_date, sessions_pkey
        ) AS next_visit_date,
        COUNT(*) OVER (PARTITION BY record_id) AS total_visits,
        MIN(visit_date) OVER (PARTITION BY record_id) AS first_visit_date,
        MAX(visit_date) OVER (PARTITION BY record_id) AS last_visit_date
    FROM base
),
repeated AS (
    SELECT *
    FROM ordered
    WHERE total_visits > 1
)
SELECT
    r.record_id,
    r.total_visits,

    -- Requested heading columns
    MAX(CASE WHEN r.visit_number = 1 THEN r.visit_date END) AS first_visit_date,
    MAX(CASE WHEN r.visit_number = 2 THEN r.visit_date END) AS second_visit_date,
    MAX(CASE WHEN r.visit_number = 3 THEN r.visit_date END) AS third_visit_date,

    -- Exact day intervals for first->second and second->third
    CAST(
        julianday(MAX(CASE WHEN r.visit_number = 2 THEN r.visit_date END))
        - julianday(MAX(CASE WHEN r.visit_number = 1 THEN r.visit_date END))
        AS INTEGER
    ) AS interval_1_to_2_days,
    CAST(
        julianday(MAX(CASE WHEN r.visit_number = 3 THEN r.visit_date END))
        - julianday(MAX(CASE WHEN r.visit_number = 2 THEN r.visit_date END))
        AS INTEGER
    ) AS interval_2_to_3_days,

    -- All visit dates (ordered) for each repeated patient
    (
        SELECT group_concat(v.visit_date, ' | ')
        FROM (
            SELECT r2.visit_date
            FROM repeated r2
            WHERE r2.record_id = r.record_id
            ORDER BY r2.visit_number
        ) v
    ) AS all_visit_dates,

    -- All day gaps to next visit (ordered) for each repeated patient
    (
        SELECT group_concat(v.gap_text, ' | ')
        FROM (
            SELECT
                CASE
                    WHEN r2.next_visit_date IS NULL THEN 'END'
                    ELSE CAST(julianday(r2.next_visit_date) - julianday(r2.visit_date) AS INTEGER)
                END AS gap_text,
                r2.visit_number
            FROM repeated r2
            WHERE r2.record_id = r.record_id
            ORDER BY r2.visit_number
        ) v
    ) AS all_intervals_days_to_next,

    MIN(r.first_visit_date) AS horizon_start_date,
    MAX(r.last_visit_date) AS horizon_end_date,
    CAST(julianday(MAX(r.last_visit_date)) - julianday(MIN(r.first_visit_date)) AS INTEGER) AS total_time_horizon_days
FROM repeated r
GROUP BY r.record_id, r.total_visits
ORDER BY r.record_id;
