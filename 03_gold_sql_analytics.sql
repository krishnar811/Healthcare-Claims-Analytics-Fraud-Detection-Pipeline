-- Databricks notebook source
USE CATALOG healthcare_dataset;

-- COMMAND ----------

CREATE SCHEMA IF NOT EXISTS healthcare_dataset.gold;

USE SCHEMA gold;

-- COMMAND ----------

CREATE OR REPLACE VIEW
healthcare_dataset.gold.vw_region_monthly_claims
AS

SELECT
    provider_state AS region,
    claim_year,
    claim_month_number,
    claim_month,
    claim_month_name,
    claim_quarter,

    COUNT(DISTINCT claim_id) AS total_claims,

    ROUND(
        AVG(billed_amount),
        2
    ) AS average_claim_amount,

    ROUND(
        SUM(billed_amount),
        2
    ) AS total_billed_amount,

    ROUND(
        SUM(approved_amount),
        2
    ) AS total_approved_amount,

    ROUND(
        SUM(patient_responsibility),
        2
    ) AS total_patient_responsibility,

    ROUND(
        100.0 * SUM(claim_approved_flag) / COUNT(*),
        2
    ) AS claim_approval_rate_pct,

    ROUND(
        100.0 * SUM(claim_rejected_flag) / COUNT(*),
        2
    ) AS claim_rejection_rate_pct,

    SUM(high_cost_claim_flag)
        AS high_cost_claim_count,

    SUM(out_of_network_flag)
        AS out_of_network_claim_count

FROM healthcare_dataset.default.vw_valid_silver_claims

GROUP BY
    provider_state,
    claim_year,
    claim_month_number,
    claim_month,
    claim_month_name,
    claim_quarter;

-- COMMAND ----------

SELECT *
FROM healthcare_dataset.gold.vw_region_monthly_claims
ORDER BY
    claim_year,
    claim_month_number,
    total_billed_amount DESC
LIMIT 20;

-- COMMAND ----------

SELECT
    SUM(total_claims) AS total_claims_from_gold
FROM healthcare_dataset.gold.vw_region_monthly_claims;

-- COMMAND ----------

SELECT
    COUNT(DISTINCT claim_id) AS total_valid_claims
FROM healthcare_dataset.default.vw_valid_silver_claims;

-- COMMAND ----------

CREATE OR REPLACE VIEW
healthcare_dataset.gold.vw_provider_performance
AS

WITH provider_summary AS (
    SELECT
        provider_id,
        provider_name,
        provider_state,
        provider_type,
        provider_specialty,
        provider_network_status,
        provider_tier,

        COUNT(DISTINCT claim_id) AS claim_count,

        ROUND(
            SUM(billed_amount),
            2
        ) AS total_billed_amount,

        ROUND(
            AVG(billed_amount),
            2
        ) AS average_billed_amount,

        ROUND(
            PERCENTILE_APPROX(
                billed_amount,
                0.5
            ),
            2
        ) AS median_billed_amount,

        ROUND(
            SUM(approved_amount),
            2
        ) AS total_approved_amount,

        ROUND(
            SUM(patient_responsibility),
            2
        ) AS total_patient_responsibility,

        ROUND(
            100.0 * SUM(claim_approved_flag) / COUNT(*),
            2
        ) AS claim_approval_rate_pct,

        SUM(high_cost_claim_flag)
            AS high_cost_claim_count,

        SUM(out_of_network_flag)
            AS out_of_network_claim_count,

        ROUND(
            AVG(length_of_stay),
            2
        ) AS average_length_of_stay

    FROM healthcare_dataset.default.vw_valid_silver_claims

    GROUP BY
        provider_id,
        provider_name,
        provider_state,
        provider_type,
        provider_specialty,
        provider_network_status,
        provider_tier
),

provider_statistics AS (
    SELECT
        *,

        AVG(total_billed_amount) OVER ()
            AS overall_provider_average_cost,

        STDDEV_SAMP(total_billed_amount) OVER ()
            AS overall_provider_cost_stddev

    FROM provider_summary
)

SELECT
    *,

    ROUND(
        CASE
            WHEN overall_provider_cost_stddev > 0
            THEN (
                total_billed_amount
                - overall_provider_average_cost
            ) / overall_provider_cost_stddev

            ELSE 0
        END,
        2
    ) AS provider_total_cost_zscore,

    CASE
        WHEN overall_provider_cost_stddev > 0
             AND (
                 total_billed_amount
                 - overall_provider_average_cost
             ) / overall_provider_cost_stddev > 3
        THEN 'Extreme Cost Outlier'

        WHEN overall_provider_cost_stddev > 0
             AND (
                 total_billed_amount
                 - overall_provider_average_cost
             ) / overall_provider_cost_stddev > 2
        THEN 'High Cost Outlier'

        WHEN high_cost_claim_count >= 5
        THEN 'Frequent High-Cost Claims'

        ELSE 'Normal'
    END AS provider_risk_flag

FROM provider_statistics;

-- COMMAND ----------

SELECT *
FROM healthcare_dataset.gold.vw_provider_performance
ORDER BY total_billed_amount DESC
LIMIT 20;

-- COMMAND ----------

SELECT
    provider_id,
    provider_name,
    provider_state,
    provider_specialty,
    claim_count,
    total_billed_amount,
    average_billed_amount,
    median_billed_amount,
    claim_approval_rate_pct,
    high_cost_claim_count,
    provider_total_cost_zscore,
    provider_risk_flag

FROM healthcare_dataset.gold.vw_provider_performance

ORDER BY total_billed_amount DESC

LIMIT 10;

-- COMMAND ----------

SELECT
    provider_risk_flag,
    COUNT(*) AS provider_count
FROM healthcare_dataset.gold.vw_provider_performance
GROUP BY provider_risk_flag
ORDER BY provider_count DESC;

-- COMMAND ----------

SELECT
    provider_id,
    provider_name,
    provider_specialty,
    claim_count,
    average_billed_amount,
    median_billed_amount,

    ROUND(
        average_billed_amount
        - median_billed_amount,
        2
    ) AS average_median_difference

FROM healthcare_dataset.gold.vw_provider_performance

ORDER BY average_median_difference DESC

LIMIT 20;

-- COMMAND ----------

SELECT
    provider_id,
    provider_name,
    provider_state,
    provider_specialty,
    claim_count,
    total_billed_amount,
    average_billed_amount,
    high_cost_claim_count,
    provider_total_cost_zscore,
    provider_risk_flag

FROM healthcare_dataset.gold.vw_provider_performance

WHERE
    claim_count >= 20
    AND provider_risk_flag <> 'Normal'

ORDER BY
    provider_total_cost_zscore DESC,
    high_cost_claim_count DESC;

-- COMMAND ----------

CREATE OR REPLACE VIEW
healthcare_dataset.gold.vw_fraud_indicators
AS

WITH provider_statistics AS (
    SELECT
        provider_id,

        COUNT(*) AS provider_claim_count,

        AVG(billed_amount)
            AS provider_average_billed_amount,

        STDDEV_SAMP(billed_amount)
            AS provider_stddev_billed_amount

    FROM healthcare_dataset.default.vw_valid_silver_claims

    GROUP BY provider_id
),

claim_scores AS (
    SELECT
        c.claim_id,
        c.claim_date,
        c.claim_month,
        c.claim_status,

        c.patient_id,
        c.age_group,

        c.provider_id,
        c.provider_name,
        c.provider_state,
        c.provider_specialty,
        c.provider_network_status,
        c.provider_tier,

        c.diagnosis_code,
        c.diagnosis_category,

        c.procedure_code,
        c.procedure_category,

        c.claim_type,
        c.length_of_stay,

        c.billed_amount,
        c.approved_amount,
        c.patient_responsibility,

        p.provider_claim_count,
        p.provider_average_billed_amount,
        p.provider_stddev_billed_amount,

        CASE
            WHEN p.provider_stddev_billed_amount > 0
            THEN (
                c.billed_amount
                - p.provider_average_billed_amount
            ) / p.provider_stddev_billed_amount

            ELSE 0
        END AS provider_claim_zscore

    FROM healthcare_dataset.default.vw_valid_silver_claims c

    INNER JOIN provider_statistics p
        ON c.provider_id = p.provider_id
)

SELECT
    *,

    CASE
        WHEN provider_claim_count < 10
        THEN 'Insufficient History'

        WHEN provider_claim_zscore > 5
        THEN 'Critical'

        WHEN provider_claim_zscore > 4
        THEN 'High'

        WHEN provider_claim_zscore > 3
        THEN 'Review'

        ELSE 'Normal'
    END AS anomaly_severity,

    CASE
        WHEN
            provider_claim_count >= 10
            AND provider_claim_zscore > 3
        THEN 1
        ELSE 0
    END AS fraud_review_flag

FROM claim_scores;

-- COMMAND ----------

SELECT
    claim_id,
    claim_date,
    provider_id,
    provider_name,
    provider_specialty,
    diagnosis_category,
    procedure_category,
    billed_amount,
    provider_average_billed_amount,
    provider_stddev_billed_amount,
    ROUND(provider_claim_zscore, 2)
        AS provider_claim_zscore,
    anomaly_severity

FROM healthcare_dataset.gold.vw_fraud_indicators

WHERE fraud_review_flag = 1

ORDER BY provider_claim_zscore DESC

LIMIT 30;

-- COMMAND ----------

SELECT
    anomaly_severity,
    COUNT(*) AS claim_count
FROM healthcare_dataset.gold.vw_fraud_indicators
GROUP BY anomaly_severity
ORDER BY
    CASE anomaly_severity
        WHEN 'Critical' THEN 1
        WHEN 'High' THEN 2
        WHEN 'Review' THEN 3
        WHEN 'Normal' THEN 4
        WHEN 'Insufficient History' THEN 5
    END;

-- COMMAND ----------

SELECT
    COUNT(*) AS total_claims,

    SUM(fraud_review_flag)
        AS suspicious_claims,

    ROUND(
        100.0 * SUM(fraud_review_flag) / COUNT(*),
        2
    ) AS suspicious_claim_rate_pct

FROM healthcare_dataset.gold.vw_fraud_indicators;

-- COMMAND ----------

SELECT
    provider_id,
    provider_name,
    provider_state,
    provider_specialty,

    COUNT(*) AS total_claims,

    SUM(fraud_review_flag)
        AS suspicious_claims,

    ROUND(
        100.0 * SUM(fraud_review_flag) / COUNT(*),
        2
    ) AS suspicious_claim_rate_pct,

    ROUND(
        MAX(provider_claim_zscore),
        2
    ) AS maximum_claim_zscore

FROM healthcare_dataset.gold.vw_fraud_indicators

GROUP BY
    provider_id,
    provider_name,
    provider_state,
    provider_specialty

HAVING SUM(fraud_review_flag) > 0

ORDER BY
    suspicious_claims DESC,
    maximum_claim_zscore DESC

LIMIT 20;

-- COMMAND ----------

SELECT
    diagnosis_category,

    COUNT(*) AS total_claims,

    SUM(fraud_review_flag)
        AS suspicious_claims,

    ROUND(
        100.0 * SUM(fraud_review_flag) / COUNT(*),
        2
    ) AS suspicious_claim_rate_pct,

    ROUND(
        AVG(billed_amount),
        2
    ) AS average_billed_amount

FROM healthcare_dataset.gold.vw_fraud_indicators

GROUP BY diagnosis_category

ORDER BY suspicious_claims DESC;

-- COMMAND ----------

SELECT
    diagnosis_category,

    COUNT(*) AS total_claims,

    SUM(fraud_review_flag)
        AS suspicious_claims,

    ROUND(
        100.0 * SUM(fraud_review_flag) / COUNT(*),
        2
    ) AS suspicious_claim_rate_pct,

    ROUND(
        AVG(billed_amount),
        2
    ) AS average_billed_amount

FROM healthcare_dataset.gold.vw_fraud_indicators

GROUP BY diagnosis_category

ORDER BY suspicious_claims DESC;

-- COMMAND ----------

CREATE OR REPLACE VIEW
healthcare_dataset.gold.vw_patient_risk
AS

WITH patient_summary AS (
    SELECT
        f.patient_id,

        MAX(s.patient_name) AS patient_name,
        MAX(s.patient_age) AS patient_age,
        MAX(s.age_group) AS age_group,
        MAX(s.patient_gender) AS patient_gender,
        MAX(s.patient_state) AS patient_state,

        COUNT(DISTINCT f.claim_id) AS claim_frequency,

        COUNT(DISTINCT f.diagnosis_category)
            AS diagnosis_category_count,

        ROUND(
            SUM(f.billed_amount),
            2
        ) AS total_billed_amount,

        ROUND(
            SUM(f.approved_amount),
            2
        ) AS total_approved_amount,

        ROUND(
            AVG(f.billed_amount),
            2
        ) AS average_claim_amount,

        SUM(s.high_cost_claim_flag)
            AS high_cost_claim_count,

        SUM(f.fraud_review_flag)
            AS suspicious_claim_count,

        MAX(f.claim_date)
            AS latest_claim_date

    FROM healthcare_dataset.gold.vw_fraud_indicators f

    INNER JOIN healthcare_dataset.default.vw_valid_silver_claims s
        ON f.claim_id = s.claim_id

    GROUP BY f.patient_id
)

SELECT
    *,

    CASE
        WHEN
            claim_frequency >= 8
            AND total_billed_amount >= 500000
        THEN 'Critical Risk'

        WHEN
            claim_frequency >= 5
            OR total_billed_amount >= 250000
            OR high_cost_claim_count >= 2
            OR suspicious_claim_count >= 2
        THEN 'High Risk'

        WHEN
            claim_frequency >= 3
            OR total_billed_amount >= 100000
            OR high_cost_claim_count >= 1
        THEN 'Medium Risk'

        ELSE 'Low Risk'
    END AS patient_risk_segment

FROM patient_summary;

-- COMMAND ----------

SELECT
    patient_risk_segment,
    COUNT(*) AS patient_count,

    ROUND(
        100.0 * COUNT(*)
        / SUM(COUNT(*)) OVER (),
        2
    ) AS patient_percentage

FROM healthcare_dataset.gold.vw_patient_risk

GROUP BY patient_risk_segment

ORDER BY
    CASE patient_risk_segment
        WHEN 'Critical Risk' THEN 1
        WHEN 'High Risk' THEN 2
        WHEN 'Medium Risk' THEN 3
        WHEN 'Low Risk' THEN 4
    END;

-- COMMAND ----------

SELECT
    patient_id,
    age_group,
    patient_state,
    claim_frequency,
    diagnosis_category_count,
    total_billed_amount,
    average_claim_amount,
    high_cost_claim_count,
    suspicious_claim_count,
    patient_risk_segment

FROM healthcare_dataset.gold.vw_patient_risk

WHERE patient_risk_segment IN (
    'Critical Risk',
    'High Risk'
)

ORDER BY
    suspicious_claim_count DESC,
    total_billed_amount DESC

LIMIT 50;

-- COMMAND ----------

SELECT
    patient_id,
    age_group,
    patient_state,
    claim_frequency,
    diagnosis_category_count,
    total_billed_amount,
    average_claim_amount,
    high_cost_claim_count,
    suspicious_claim_count,
    patient_risk_segment

FROM healthcare_dataset.gold.vw_patient_risk

WHERE patient_risk_segment IN (
    'Critical Risk',
    'High Risk'
)

ORDER BY
    suspicious_claim_count DESC,
    total_billed_amount DESC

LIMIT 50;

-- COMMAND ----------

CREATE OR REPLACE VIEW
healthcare_dataset.gold.vw_diagnosis_yoy
AS

WITH annual_diagnosis_summary AS (
    SELECT
        claim_year,
        diagnosis_category,

        COUNT(DISTINCT claim_id)
            AS claim_count,

        ROUND(
            SUM(billed_amount),
            2
        ) AS total_billed_amount,

        ROUND(
            SUM(approved_amount),
            2
        ) AS total_approved_amount,

        ROUND(
            AVG(billed_amount),
            2
        ) AS average_billed_amount

    FROM healthcare_dataset.default.vw_valid_silver_claims

    GROUP BY
        claim_year,
        diagnosis_category
),

previous_year_comparison AS (
    SELECT
        claim_year,
        diagnosis_category,
        claim_count,
        total_billed_amount,
        total_approved_amount,
        average_billed_amount,

        LAG(total_billed_amount) OVER (
            PARTITION BY diagnosis_category
            ORDER BY claim_year
        ) AS previous_year_billed_amount,

        LAG(claim_count) OVER (
            PARTITION BY diagnosis_category
            ORDER BY claim_year
        ) AS previous_year_claim_count

    FROM annual_diagnosis_summary
)

SELECT
    claim_year,
    diagnosis_category,
    claim_count,
    total_billed_amount,
    total_approved_amount,
    average_billed_amount,
    previous_year_billed_amount,
    previous_year_claim_count,

    ROUND(
        100.0 * (
            total_billed_amount
            - previous_year_billed_amount
        )
        / NULLIF(previous_year_billed_amount, 0),
        2
    ) AS billed_amount_yoy_growth_pct,

    ROUND(
        100.0 * (
            claim_count
            - previous_year_claim_count
        )
        / NULLIF(previous_year_claim_count, 0),
        2
    ) AS claim_volume_yoy_growth_pct

FROM previous_year_comparison;

-- COMMAND ----------

SELECT
    claim_year,
    diagnosis_category,
    claim_count,
    total_billed_amount,
    previous_year_billed_amount,
    billed_amount_yoy_growth_pct,
    claim_volume_yoy_growth_pct

FROM healthcare_dataset.gold.vw_diagnosis_yoy

ORDER BY
    diagnosis_category,
    claim_year

LIMIT 50;

-- COMMAND ----------

SELECT
    claim_year,
    diagnosis_category,
    total_billed_amount,
    previous_year_billed_amount,
    billed_amount_yoy_growth_pct,
    claim_volume_yoy_growth_pct

FROM healthcare_dataset.gold.vw_diagnosis_yoy

WHERE billed_amount_yoy_growth_pct IS NOT NULL

ORDER BY billed_amount_yoy_growth_pct DESC

LIMIT 20;

-- COMMAND ----------

SELECT
    claim_year,
    diagnosis_category,
    total_billed_amount,
    previous_year_billed_amount,
    billed_amount_yoy_growth_pct,
    claim_volume_yoy_growth_pct

FROM healthcare_dataset.gold.vw_diagnosis_yoy

WHERE billed_amount_yoy_growth_pct IS NOT NULL

ORDER BY billed_amount_yoy_growth_pct ASC

LIMIT 20;

-- COMMAND ----------

SELECT
    claim_year,
    diagnosis_category,
    billed_amount_yoy_growth_pct,
    claim_volume_yoy_growth_pct,

    CASE
        WHEN billed_amount_yoy_growth_pct > 0
             AND claim_volume_yoy_growth_pct > 0
        THEN 'Cost and Volume Increasing'

        WHEN billed_amount_yoy_growth_pct > 0
             AND claim_volume_yoy_growth_pct <= 0
        THEN 'Cost Increasing Without Volume Growth'

        WHEN billed_amount_yoy_growth_pct <= 0
             AND claim_volume_yoy_growth_pct > 0
        THEN 'Volume Increasing but Cost Stable/Declining'

        ELSE 'Cost and Volume Declining'
    END AS trend_category

FROM healthcare_dataset.gold.vw_diagnosis_yoy

WHERE billed_amount_yoy_growth_pct IS NOT NULL

ORDER BY
    claim_year,
    diagnosis_category;

-- COMMAND ----------

CREATE OR REPLACE VIEW
healthcare_dataset.gold.vw_executive_claims
AS

SELECT
    claim_id,
    claim_date,
    claim_year,
    claim_month_number,
    claim_month,
    claim_month_name,
    claim_quarter,

    claim_type,
    claim_status,
    rejection_reason,

    patient_id,
    patient_age,
    age_group,
    patient_gender,
    patient_state,

    provider_id,
    provider_name,
    provider_state,
    provider_type,
    provider_specialty,
    provider_network_status,
    provider_tier,

    diagnosis_code,
    diagnosis_name,
    diagnosis_category,

    procedure_code,
    procedure_name,
    procedure_category,

    length_of_stay,
    billed_amount,
    approved_amount,
    patient_responsibility,
    amount_approval_ratio,
    cost_category,

    claim_approved_flag,
    claim_rejected_flag,
    out_of_network_flag,
    high_cost_claim_flag,

    record_quality_status

FROM healthcare_dataset.default.vw_valid_silver_claims;

-- COMMAND ----------

SELECT
    COUNT(*) AS total_records,
    COUNT(DISTINCT claim_id) AS unique_claims
FROM healthcare_dataset.gold.vw_executive_claims;

-- COMMAND ----------

SELECT
    COUNT(DISTINCT claim_id)
        AS total_claims,

    ROUND(
        SUM(billed_amount),
        2
    ) AS total_billed_amount,

    ROUND(
        SUM(approved_amount),
        2
    ) AS total_approved_amount,

    ROUND(
        SUM(patient_responsibility),
        2
    ) AS total_patient_responsibility,

    ROUND(
        AVG(billed_amount),
        2
    ) AS average_claim_amount,

    ROUND(
        100.0 * SUM(claim_approved_flag) / COUNT(*),
        2
    ) AS claim_approval_rate_pct,

    ROUND(
        100.0 * SUM(claim_rejected_flag) / COUNT(*),
        2
    ) AS claim_rejection_rate_pct,

    SUM(high_cost_claim_flag)
        AS high_cost_claims,

    SUM(out_of_network_flag)
        AS out_of_network_claims

FROM healthcare_dataset.gold.vw_executive_claims;

-- COMMAND ----------

SELECT
    claim_year,
    claim_month_number,
    claim_month,

    COUNT(DISTINCT claim_id)
        AS total_claims,

    ROUND(
        SUM(billed_amount),
        2
    ) AS total_billed_amount,

    ROUND(
        SUM(approved_amount),
        2
    ) AS total_approved_amount,

    ROUND(
        AVG(billed_amount),
        2
    ) AS average_claim_amount,

    ROUND(
        100.0 * SUM(claim_approved_flag) / COUNT(*),
        2
    ) AS approval_rate_pct

FROM healthcare_dataset.gold.vw_executive_claims

GROUP BY
    claim_year,
    claim_month_number,
    claim_month

ORDER BY
    claim_year,
    claim_month_number;

-- COMMAND ----------

SELECT
    claim_status,

    COUNT(DISTINCT claim_id)
        AS claim_count,

    ROUND(
        SUM(billed_amount),
        2
    ) AS total_billed_amount,

    ROUND(
        AVG(billed_amount),
        2
    ) AS average_billed_amount

FROM healthcare_dataset.gold.vw_executive_claims

GROUP BY claim_status

ORDER BY claim_count DESC;

-- COMMAND ----------

SELECT
    rejection_reason,

    COUNT(DISTINCT claim_id)
        AS rejected_claim_count,

    ROUND(
        SUM(billed_amount),
        2
    ) AS rejected_billed_amount

FROM healthcare_dataset.gold.vw_executive_claims

WHERE claim_status = 'Rejected'

GROUP BY rejection_reason

ORDER BY rejected_claim_count DESC;

-- COMMAND ----------

SELECT
    (
        SELECT COUNT(DISTINCT claim_id)
        FROM healthcare_dataset.default.vw_valid_silver_claims
    ) AS silver_valid_claims,

    (
        SELECT COUNT(DISTINCT claim_id)
        FROM healthcare_dataset.gold.vw_executive_claims
    ) AS executive_gold_claims;

-- COMMAND ----------

SELECT
    SUM(total_claims) AS regional_total_claims,

    ROUND(
        SUM(total_billed_amount),
        2
    ) AS regional_total_billed_amount,

    ROUND(
        SUM(total_approved_amount),
        2
    ) AS regional_total_approved_amount

FROM healthcare_dataset.gold.vw_region_monthly_claims;

-- COMMAND ----------

SELECT
    SUM(claim_count) AS provider_total_claims,

    ROUND(
        SUM(total_billed_amount),
        2
    ) AS provider_total_billed_amount,

    ROUND(
        SUM(total_approved_amount),
        2
    ) AS provider_total_approved_amount

FROM healthcare_dataset.gold.vw_provider_performance;

-- COMMAND ----------

SELECT
    COUNT(*) AS fraud_view_records,

    COUNT(DISTINCT claim_id)
        AS unique_claims,

    SUM(fraud_review_flag)
        AS suspicious_claims,

    ROUND(
        100.0 * SUM(fraud_review_flag) / COUNT(*),
        2
    ) AS suspicious_claim_rate_pct

FROM healthcare_dataset.gold.vw_fraud_indicators;

-- COMMAND ----------

SELECT
    'Executive Claims' AS gold_object,
    COUNT(*) AS row_count
FROM healthcare_dataset.gold.vw_executive_claims

UNION ALL

SELECT
    'Regional Monthly Claims',
    COUNT(*)
FROM healthcare_dataset.gold.vw_region_monthly_claims

UNION ALL

SELECT
    'Provider Performance',
    COUNT(*)
FROM healthcare_dataset.gold.vw_provider_performance

UNION ALL

SELECT
    'Fraud Indicators',
    COUNT(*)
FROM healthcare_dataset.gold.vw_fraud_indicators

UNION ALL

SELECT
    'Patient Risk',
    COUNT(*)
FROM healthcare_dataset.gold.vw_patient_risk

UNION ALL

SELECT
    'Diagnosis YoY',
    COUNT(*)
FROM healthcare_dataset.gold.vw_diagnosis_yoy;

-- COMMAND ----------

