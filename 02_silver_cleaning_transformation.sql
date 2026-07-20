-- Databricks notebook source
USE CATALOG healthcare_dataset;
USE SCHEMA default;

-- COMMAND ----------

SELECT
    COUNT(*) AS total_records,
    COUNT(DISTINCT claim_id) AS unique_claims,
    COUNT(*) - COUNT(DISTINCT claim_id) AS duplicate_claim_ids
FROM healthcare_dataset.default.bronze_claims;

-- COMMAND ----------

DESCRIBE TABLE healthcare_dataset.default.bronze_claims;

-- COMMAND ----------

SELECT
    SUM(CASE WHEN claim_id IS NULL OR TRIM(claim_id) = '' THEN 1 ELSE 0 END)
        AS missing_claim_id,

    SUM(CASE WHEN patient_id IS NULL OR TRIM(patient_id) = '' THEN 1 ELSE 0 END)
        AS missing_patient_id,

    SUM(CASE WHEN provider_id IS NULL OR TRIM(provider_id) = '' THEN 1 ELSE 0 END)
        AS missing_provider_id,

    SUM(CASE WHEN claim_date IS NULL OR TRIM(claim_date) = '' THEN 1 ELSE 0 END)
        AS missing_claim_date,

    SUM(CASE WHEN billed_amount IS NULL THEN 1 ELSE 0 END)
        AS missing_billed_amount,

    SUM(CASE WHEN rejection_reason IS NULL OR TRIM(rejection_reason) = '' THEN 1 ELSE 0 END)
        AS missing_rejection_reason

FROM healthcare_dataset.default.bronze_claims;

-- COMMAND ----------

SELECT
    claim_status,
    COUNT(*) AS claim_count,
    SUM(
        CASE
            WHEN rejection_reason IS NULL
                 OR TRIM(rejection_reason) = ''
            THEN 1
            ELSE 0
        END
    ) AS missing_rejection_reason_count
FROM healthcare_dataset.default.bronze_claims
GROUP BY claim_status
ORDER BY claim_count DESC;

-- COMMAND ----------

CREATE OR REPLACE TABLE healthcare_dataset.default.silver_claims_base
USING DELTA
AS

WITH ranked_claims AS (
    SELECT
        *,
        ROW_NUMBER() OVER (
            PARTITION BY claim_id
            ORDER BY _ingestion_timestamp DESC
        ) AS duplicate_rank
    FROM healthcare_dataset.default.bronze_claims
)

SELECT
    TRIM(claim_id) AS claim_id,

    TO_DATE(
        claim_date,
        'yyyy-MM-dd'
    ) AS claim_date,

    INITCAP(LOWER(TRIM(claim_type))) AS claim_type,

    INITCAP(LOWER(TRIM(claim_status))) AS claim_status,

    CASE
        WHEN LOWER(TRIM(claim_status)) = 'rejected'
        THEN COALESCE(
            NULLIF(TRIM(rejection_reason), ''),
            'Reason Not Recorded'
        )
        ELSE 'Not Applicable'
    END AS rejection_reason,

    TRIM(patient_id) AS patient_id,
    TRIM(patient_name) AS patient_name,
    INITCAP(LOWER(TRIM(patient_gender))) AS patient_gender,
    patient_age,
    UPPER(TRIM(patient_blood_type)) AS patient_blood_type,
    INITCAP(LOWER(TRIM(patient_city))) AS patient_city,
    INITCAP(LOWER(TRIM(patient_state))) AS patient_state,

    REGEXP_REPLACE(
        TRIM(insurance_provider),
        '\\s+',
        ' '
    ) AS insurance_provider,

    TRIM(provider_id) AS provider_id,
    TRIM(provider_name) AS provider_name,
    INITCAP(LOWER(TRIM(provider_type))) AS provider_type,
    INITCAP(LOWER(TRIM(provider_specialty))) AS provider_specialty,
    INITCAP(LOWER(TRIM(provider_city))) AS provider_city,
    INITCAP(LOWER(TRIM(provider_state))) AS provider_state,

    CASE
        WHEN LOWER(TRIM(provider_network_status)) LIKE '%out%'
        THEN 'Out-of-Network'
        ELSE 'In-Network'
    END AS provider_network_status,

    INITCAP(LOWER(TRIM(provider_tier))) AS provider_tier,

    TRIM(diagnosis_id) AS diagnosis_id,

    UPPER(
        REGEXP_REPLACE(
            TRIM(diagnosis_code),
            '\\s+',
            ''
        )
    ) AS diagnosis_code,

    INITCAP(LOWER(TRIM(diagnosis_name))) AS diagnosis_name,

    INITCAP(
        LOWER(
            TRIM(diagnosis_category)
        )
    ) AS diagnosis_category,

    TRIM(procedure_id) AS procedure_id,

    UPPER(
        REGEXP_REPLACE(
            TRIM(CAST(procedure_code AS STRING)),
            '\\s+',
            ''
        )
    ) AS procedure_code,

    INITCAP(LOWER(TRIM(procedure_name))) AS procedure_name,

    INITCAP(
        LOWER(
            TRIM(procedure_category)
        )
    ) AS procedure_category,

    TO_DATE(
        service_start_date,
        'yyyy-MM-dd'
    ) AS service_start_date,

    TO_DATE(
        service_end_date,
        'yyyy-MM-dd'
    ) AS service_end_date,

    length_of_stay,
    billed_amount,
    approved_amount,
    patient_responsibility,

    _source_file,
    _source_file_name,
    _source_file_size,
    _source_file_modification_time,
    _ingestion_timestamp,
    _batch_id

FROM ranked_claims
WHERE duplicate_rank = 1;

-- COMMAND ----------

SELECT
    COUNT(*) AS total_records,
    COUNT(DISTINCT claim_id) AS unique_claims,
    COUNT(*) - COUNT(DISTINCT claim_id)
        AS remaining_duplicates
FROM healthcare_dataset.default.silver_claims_base;

-- COMMAND ----------

DESCRIBE TABLE healthcare_dataset.default.silver_claims_base;

-- COMMAND ----------

SELECT
    claim_status,
    COUNT(*) AS claim_count
FROM healthcare_dataset.default.silver_claims_base
GROUP BY claim_status
ORDER BY claim_count DESC;

-- COMMAND ----------

SELECT
    claim_status,
    rejection_reason,
    COUNT(*) AS claim_count
FROM healthcare_dataset.default.silver_claims_base
GROUP BY
    claim_status,
    rejection_reason
ORDER BY
    claim_status,
    claim_count DESC;

-- COMMAND ----------

CREATE OR REPLACE TABLE healthcare_dataset.default.silver_claims_validated
USING DELTA
AS

SELECT
    claim_id,
    claim_date,
    claim_type,
    claim_status,
    rejection_reason,

    patient_id,
    patient_name,
    patient_gender,

    CASE
        WHEN patient_age BETWEEN 0 AND 120
        THEN patient_age
        ELSE NULL
    END AS patient_age,

    patient_blood_type,
    patient_city,
    patient_state,
    insurance_provider,

    provider_id,
    provider_name,
    provider_type,
    provider_specialty,
    provider_city,
    provider_state,
    provider_network_status,
    provider_tier,

    diagnosis_id,
    diagnosis_code,
    diagnosis_name,
    diagnosis_category,

    procedure_id,
    procedure_code,
    procedure_name,
    procedure_category,

    service_start_date,
    service_end_date,

    CASE
        WHEN length_of_stay >= 0
        THEN length_of_stay
        ELSE 0
    END AS length_of_stay,

    DATEDIFF(
        service_end_date,
        service_start_date
    ) AS calculated_length_of_stay,

    CASE
        WHEN billed_amount >= 0
        THEN billed_amount
        ELSE NULL
    END AS billed_amount,

    CASE
        WHEN approved_amount >= 0
        THEN approved_amount
        ELSE NULL
    END AS approved_amount,

    CASE
        WHEN patient_responsibility >= 0
        THEN patient_responsibility
        ELSE NULL
    END AS patient_responsibility,

    CASE
        WHEN service_start_date IS NULL
             OR service_end_date IS NULL
        THEN 'Missing Service Date'

        WHEN service_end_date < service_start_date
        THEN 'Invalid Service Date Range'

        WHEN claim_date < service_start_date
        THEN 'Claim Before Service'

        ELSE 'Valid'
    END AS date_quality_flag,

    _source_file,
    _source_file_name,
    _source_file_size,
    _source_file_modification_time,
    _ingestion_timestamp,
    _batch_id

FROM healthcare_dataset.default.silver_claims_base;

-- COMMAND ----------

SELECT
    COUNT(*) AS total_records,

    SUM(
        CASE
            WHEN patient_age IS NULL
            THEN 1
            ELSE 0
        END
    ) AS invalid_or_missing_age_count,

    MIN(patient_age) AS minimum_age,
    MAX(patient_age) AS maximum_age

FROM healthcare_dataset.default.silver_claims_validated;

-- COMMAND ----------

SELECT
    SUM(
        CASE
            WHEN billed_amount IS NULL
            THEN 1
            ELSE 0
        END
    ) AS invalid_billed_amounts,

    SUM(
        CASE
            WHEN approved_amount IS NULL
            THEN 1
            ELSE 0
        END
    ) AS invalid_approved_amounts,

    SUM(
        CASE
            WHEN patient_responsibility IS NULL
            THEN 1
            ELSE 0
        END
    ) AS invalid_patient_responsibility,

    MIN(billed_amount) AS minimum_billed_amount,
    MAX(billed_amount) AS maximum_billed_amount

FROM healthcare_dataset.default.silver_claims_validated;

-- COMMAND ----------

SELECT
    date_quality_flag,
    COUNT(*) AS record_count
FROM healthcare_dataset.default.silver_claims_validated
GROUP BY date_quality_flag
ORDER BY record_count DESC;

-- COMMAND ----------

SELECT
    COUNT(*) AS total_records,

    SUM(
        CASE
            WHEN length_of_stay
                 <> calculated_length_of_stay
            THEN 1
            ELSE 0
        END
    ) AS length_of_stay_mismatch_count

FROM healthcare_dataset.default.silver_claims_validated;

-- COMMAND ----------

CREATE OR REPLACE TABLE healthcare_dataset.default.silver_claims_quality
USING DELTA
AS

SELECT
    *,

    CASE
        WHEN claim_id IS NULL
             OR TRIM(claim_id) = ''
        THEN 'Invalid Claim ID'

        WHEN patient_id IS NULL
             OR TRIM(patient_id) = ''
        THEN 'Invalid Patient ID'

        WHEN provider_id IS NULL
             OR TRIM(provider_id) = ''
        THEN 'Invalid Provider ID'

        WHEN claim_date IS NULL
        THEN 'Invalid Claim Date'

        WHEN patient_age IS NULL
        THEN 'Invalid Patient Age'

        WHEN billed_amount IS NULL
        THEN 'Invalid Billed Amount'

        WHEN approved_amount IS NULL
        THEN 'Invalid Approved Amount'

        WHEN patient_responsibility IS NULL
        THEN 'Invalid Patient Responsibility'

        WHEN date_quality_flag <> 'Valid'
        THEN date_quality_flag

        ELSE 'Valid'
    END AS record_quality_status

FROM healthcare_dataset.default.silver_claims_validated;

-- COMMAND ----------

SELECT
    record_quality_status,
    COUNT(*) AS record_count,
    ROUND(
        100.0 * COUNT(*) / SUM(COUNT(*)) OVER (),
        2
    ) AS record_percentage
FROM healthcare_dataset.default.silver_claims_quality
GROUP BY record_quality_status
ORDER BY record_count DESC;

-- COMMAND ----------

CREATE OR REPLACE TABLE healthcare_dataset.default.silver_claims
USING DELTA
AS

SELECT
    *,

    YEAR(claim_date) AS claim_year,

    MONTH(claim_date) AS claim_month_number,

    DATE_FORMAT(
        claim_date,
        'yyyy-MM'
    ) AS claim_month,

    DATE_FORMAT(
        claim_date,
        'MMM'
    ) AS claim_month_name,

    CONCAT(
        'Q',
        QUARTER(claim_date)
    ) AS claim_quarter,

    CASE
        WHEN patient_age < 18
        THEN '0-17'

        WHEN patient_age < 30
        THEN '18-29'

        WHEN patient_age < 45
        THEN '30-44'

        WHEN patient_age < 60
        THEN '45-59'

        WHEN patient_age < 75
        THEN '60-74'

        ELSE '75+'
    END AS age_group,

    CASE
        WHEN billed_amount < 5000
        THEN 'Low'

        WHEN billed_amount < 25000
        THEN 'Moderate'

        WHEN billed_amount < 100000
        THEN 'High'

        ELSE 'Very High'
    END AS cost_category,

    CASE
        WHEN billed_amount > 0
        THEN approved_amount / billed_amount
        ELSE 0
    END AS amount_approval_ratio,

    CASE
        WHEN claim_status = 'Approved'
        THEN 1
        ELSE 0
    END AS claim_approved_flag,

    CASE
        WHEN claim_status = 'Rejected'
        THEN 1
        ELSE 0
    END AS claim_rejected_flag,

    CASE
        WHEN provider_network_status = 'Out-of-Network'
        THEN 1
        ELSE 0
    END AS out_of_network_flag,

    CASE
        WHEN billed_amount >= 100000
        THEN 1
        ELSE 0
    END AS high_cost_claim_flag

FROM healthcare_dataset.default.silver_claims_quality;

-- COMMAND ----------

SELECT
    COUNT(*) AS total_records,
    COUNT(DISTINCT claim_id) AS unique_claims,
    COUNT(*) - COUNT(DISTINCT claim_id)
        AS duplicate_claim_ids
FROM healthcare_dataset.default.silver_claims;

-- COMMAND ----------

SELECT
    claim_date,
    claim_year,
    claim_month_number,
    claim_month,
    claim_month_name,
    claim_quarter
FROM healthcare_dataset.default.silver_claims
ORDER BY claim_date
LIMIT 20;

-- COMMAND ----------

SELECT
    age_group,
    COUNT(*) AS claim_count,
    ROUND(
        AVG(billed_amount),
        2
    ) AS average_billed_amount
FROM healthcare_dataset.default.silver_claims
GROUP BY age_group
ORDER BY age_group;

-- COMMAND ----------

SELECT
    cost_category,
    COUNT(*) AS claim_count,
    ROUND(
        MIN(billed_amount),
        2
    ) AS minimum_billed_amount,
    ROUND(
        MAX(billed_amount),
        2
    ) AS maximum_billed_amount,
    ROUND(
        AVG(billed_amount),
        2
    ) AS average_billed_amount
FROM healthcare_dataset.default.silver_claims
GROUP BY cost_category
ORDER BY
    CASE cost_category
        WHEN 'Low' THEN 1
        WHEN 'Moderate' THEN 2
        WHEN 'High' THEN 3
        WHEN 'Very High' THEN 4
    END;

-- COMMAND ----------

SELECT
    claim_status,

    COUNT(*) AS claim_count,

    SUM(claim_approved_flag)
        AS approved_flag_total,

    SUM(claim_rejected_flag)
        AS rejected_flag_total

FROM healthcare_dataset.default.silver_claims
GROUP BY claim_status
ORDER BY claim_count DESC;

-- COMMAND ----------

SELECT
    ROUND(
        MIN(amount_approval_ratio),
        4
    ) AS minimum_approval_ratio,

    ROUND(
        AVG(amount_approval_ratio),
        4
    ) AS average_approval_ratio,

    ROUND(
        MAX(amount_approval_ratio),
        4
    ) AS maximum_approval_ratio

FROM healthcare_dataset.default.silver_claims;

-- COMMAND ----------

SELECT
    claim_id,
    billed_amount,
    approved_amount,
    amount_approval_ratio
FROM healthcare_dataset.default.silver_claims
WHERE amount_approval_ratio > 1
ORDER BY amount_approval_ratio DESC
LIMIT 20;

-- COMMAND ----------

SELECT
    record_quality_status,
    COUNT(*) AS record_count,
    ROUND(
        100.0 * COUNT(*)
        / SUM(COUNT(*)) OVER (),
        2
    ) AS record_percentage
FROM healthcare_dataset.default.silver_claims
GROUP BY record_quality_status
ORDER BY record_count DESC;

-- COMMAND ----------

CREATE OR REPLACE VIEW healthcare_dataset.default.vw_valid_silver_claims
AS

SELECT *
FROM healthcare_dataset.default.silver_claims
WHERE record_quality_status = 'Valid';

-- COMMAND ----------

SELECT
    COUNT(*) AS valid_records,
    COUNT(DISTINCT claim_id) AS unique_valid_claims
FROM healthcare_dataset.default.vw_valid_silver_claims;

-- COMMAND ----------

