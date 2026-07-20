# Healthcare-Claims-Analytics-Fraud-Detection-Pipeline

An end-to-end healthcare claims analytics project built in **Databricks** using **Python, SQL, Delta Lake, scikit-learn, and Power BI**.

The project processes 120,000 healthcare claim records through Bronze, Silver, and Gold data layers, performs provider and patient analytics, identifies suspicious claims using statistical rules and machine learning, and prepares business-ready datasets for reporting.

---

## Project Objective

The objective is to build a production-style healthcare claims analytics pipeline that helps an insurance or healthcare organization:

- Monitor claim volume and cost trends
- Measure approval and rejection performance
- Compare provider behavior
- Identify unusual or suspicious claims
- Segment patients by financial and utilization risk
- Analyze diagnosis-level year-over-year cost trends
- Deliver insights through a Power BI dashboard

This project was designed for the **Business Technology Solutions Associate – Gen AI** role at **ZS Associates**, with a strong focus on:

- Databricks
- SQL
- Python
- Delta Lake
- Machine Learning
- Power BI
- Business problem-solving

---

## Technology Stack

| Area | Tools |
|---|---|
| Cloud analytics platform | Databricks |
| File storage | Unity Catalog Volumes |
| Data storage | Delta Lake |
| Data ingestion | Python |
| Data transformation | Databricks SQL |
| Analytics | SQL, pandas |
| Machine learning | scikit-learn |
| Visualization | Matplotlib |
| Dashboard | Power BI |
| Version control | GitHub |

> The project uses Python for ingestion and analytics, SQL for Silver and Gold transformations, and a lightweight Isolation Forest model for anomaly detection.

---

## Dataset Overview

The project uses one healthcare claims CSV dataset with approximately:

- **120,000 claim records**
- **38 source columns**
- Claim period from **2022 to 2025**
- **33,821 patients**
- **2,500 providers**
- Multiple diagnosis and procedure categories

Important fields include:

- `claim_id`
- `claim_date`
- `claim_type`
- `claim_status`
- `rejection_reason`
- `patient_id`
- `patient_age`
- `patient_state`
- `provider_id`
- `provider_name`
- `provider_specialty`
- `provider_state`
- `provider_network_status`
- `diagnosis_code`
- `diagnosis_category`
- `procedure_code`
- `procedure_category`
- `service_start_date`
- `service_end_date`
- `length_of_stay`
- `billed_amount`
- `approved_amount`
- `patient_responsibility`

---

## Key Dataset Findings

Initial profiling showed:

- 120,000 total claims
- 120,000 unique claim IDs
- No duplicate claim IDs
- Missing values mainly in `rejection_reason`
- Average billed amount significantly higher than the median
- Strong right-skew in claim costs
- Presence of high-cost claims suitable for outlier analysis

The main financial field used for anomaly detection is:

```text
billed_amount
```

---

## Project Architecture

```text
Healthcare Claims CSV
        |
        v
Databricks Unity Catalog Volume
        |
        v
Bronze Delta Table
- Raw source data
- Ingestion timestamp
- Source file metadata
- Batch ID
        |
        v
Silver Delta Tables
- Deduplication
- Date conversion
- Missing-value handling
- Code standardization
- Numeric validation
- Data-quality flags
- Derived business features
        |
        v
Gold SQL Views
- Executive claims
- Regional monthly summary
- Provider performance
- Fraud indicators
- Patient risk
- Diagnosis YoY trends
        |
        v
Python Analytics and ML
- Monthly trends
- Regional analysis
- Provider analysis
- Isolation Forest
- SQL + ML risk combination
        |
        v
Power BI Dashboard
```

---

## Medallion Architecture

### Bronze Layer

The Bronze layer stores the raw claims data in Delta format.

Additional metadata fields include:

- `_source_file`
- `_source_file_name`
- `_source_file_size`
- `_source_file_modification_time`
- `_ingestion_timestamp`
- `_batch_id`

The project uses Unity Catalog-compatible metadata:

```python
F.col("_metadata.file_path")
```

instead of:

```python
F.input_file_name()
```

because `input_file_name()` is not supported in this Unity Catalog setup.

### Silver Layer

The Silver layer performs:

- Duplicate removal
- Date conversion
- Text trimming
- Categorical standardization
- Diagnosis and procedure code standardization
- Missing-value handling
- Age validation
- Monetary validation
- Service-date validation
- Length-of-stay checks
- Data-quality classification
- Business feature creation

### Gold Layer

The Gold layer contains business-ready views for reporting and analysis.

---

## Databricks Project Structure

```text
Healthcare_Claims_Analytics/
│
├── 01_bronze_ingestion_python
├── 02_silver_cleaning_transformation
├── 03_gold_sql_analytics
└── 04_python_analytics_ml
```

Recommended Unity Catalog structure:

```text
Catalog: healthcare_dataset
Schema: default
Volume: data
```

Example source path:

```text
/Volumes/healthcare_dataset/default/data/healthcare_claims_raw.csv
```

---

## Silver Layer Objects

The Silver workflow creates:

```text
healthcare_dataset.default.silver_claims_base
healthcare_dataset.default.silver_claims_validated
healthcare_dataset.default.silver_claims_quality
healthcare_dataset.default.silver_claims
healthcare_dataset.default.vw_valid_silver_claims
```

### Purpose of Each Object

| Object | Purpose |
|---|---|
| `silver_claims_base` | Deduplicated and standardized source data |
| `silver_claims_validated` | Numeric and date validation |
| `silver_claims_quality` | Record-quality classification |
| `silver_claims` | Final enriched Silver table |
| `vw_valid_silver_claims` | Valid claims only for Gold analytics |

---

## Feature Engineering

The Silver layer creates the following analytical fields:

### Date Features

- `claim_year`
- `claim_month_number`
- `claim_month`
- `claim_month_name`
- `claim_quarter`

### Patient Features

- `age_group`

Age bands:

```text
0-17
18-29
30-44
45-59
60-74
75+
```

### Cost Features

- `cost_category`
- `amount_approval_ratio`
- `high_cost_claim_flag`

Cost categories:

| Category | Billed amount |
|---|---:|
| Low | Below 5,000 |
| Moderate | 5,000–24,999 |
| High | 25,000–99,999 |
| Very High | 100,000 and above |

### Operational Flags

- `claim_approved_flag`
- `claim_rejected_flag`
- `out_of_network_flag`
- `date_quality_flag`
- `record_quality_status`

---

## Gold Analytics Views

### 1. Regional Monthly Claims

```text
healthcare_dataset.gold.vw_region_monthly_claims
```

Calculates:

- Total claims
- Average claim amount
- Total billed amount
- Total approved amount
- Patient responsibility
- Approval rate
- Rejection rate
- High-cost claim count
- Out-of-network claim count

### 2. Provider Performance

```text
healthcare_dataset.gold.vw_provider_performance
```

Calculates:

- Provider claim count
- Total billed amount
- Average billed amount
- Median billed amount
- Total approved amount
- Approval rate
- High-cost claim frequency
- Provider total-cost Z-score
- Provider risk flag

### 3. Fraud Indicators

```text
healthcare_dataset.gold.vw_fraud_indicators
```

Flags claims where:

```text
billed amount > provider average + 3 standard deviations
```

Severity levels:

- Normal
- Review
- High
- Critical
- Insufficient History

### 4. Patient Risk

```text
healthcare_dataset.gold.vw_patient_risk
```

Segments patients using:

- Claim frequency
- Total billed amount
- Diagnosis-category count
- High-cost claim count
- Suspicious claim count

Risk segments:

- Critical Risk
- High Risk
- Medium Risk
- Low Risk

### 5. Diagnosis Year-over-Year Trends

```text
healthcare_dataset.gold.vw_diagnosis_yoy
```

Uses the SQL `LAG()` function to calculate:

- Previous-year billed amount
- Previous-year claim count
- YoY billed growth
- YoY claim-volume growth

### 6. Executive Claims View

```text
healthcare_dataset.gold.vw_executive_claims
```

Contains claim-level fields required for reporting and Power BI.

---

## SQL Analytics Covered

The project includes SQL queries for:

- Claims by region and month
- Top 10 providers by total billed amount
- Provider benchmarking
- Patient risk segmentation
- Fraud indicators using provider-level standard deviation
- Diagnosis year-over-year cost trends
- Executive KPIs
- Rejection reason analysis
- Data-quality reconciliation
- Silver-to-Gold financial validation

SQL concepts demonstrated:

- Common Table Expressions
- `CASE` statements
- `GROUP BY`
- Conditional aggregation
- `ROW_NUMBER`
- `LAG`
- Window functions
- `STDDEV_SAMP`
- `PERCENTILE_APPROX`
- Multi-table joins
- Data reconciliation

---

## Python Analytics

Python is used for:

- Monthly billed versus approved trend
- Monthly claim-volume trend
- Regional cost analysis
- Provider cost analysis
- Provider volume-versus-cost scatter plot
- Lightweight anomaly detection
- SQL and ML flag comparison

Spark aggregation is used only where required for reading Databricks tables in the completed notebook. The ML model itself uses pandas and scikit-learn.

---

## Machine Learning

### Isolation Forest

A lightweight Isolation Forest model identifies unusual claims using six numerical features:

- `billed_amount`
- `approved_amount`
- `patient_responsibility`
- `length_of_stay`
- `provider_claim_count`
- `provider_claim_zscore`

Model steps:

1. Load claim-level fraud data
2. Handle missing values
3. Convert selected columns to pandas
4. Apply log transformation to monetary features
5. Standardize features
6. Train Isolation Forest
7. Generate anomaly scores
8. Compare ML flags with SQL flags

Model configuration:

```python
IsolationForest(
    n_estimators=150,
    contamination=0.01,
    random_state=42,
    n_jobs=-1
)
```

The contamination value is a project assumption and does not represent a confirmed fraud rate.

---

## Combined Claim Risk

The SQL and ML flags are combined into:

| Status | Meaning |
|---|---|
| High Priority Review | Flagged by both SQL and ML |
| Statistical Review | Flagged only by SQL |
| ML Review | Flagged only by Isolation Forest |
| Normal | Flagged by neither |

The final anomaly results are saved as:

```text
healthcare_dataset.gold.claim_anomaly_scores
```

---

## Power BI Dashboard Design

The planned dashboard contains four pages.

### Page 1: Executive Summary

KPIs:

- Total Claims
- Total Billed Amount
- Total Approved Amount
- Average Claim Amount
- Claim Approval Rate
- Suspicious Claims

Visuals:

- Monthly billed and approved trend
- Claim-status distribution
- Top rejection reasons
- Cost-category breakdown

### Page 2: Regional Analysis

Visuals:

- State map
- Regional billed amount
- Regional claim volume
- Regional approval rate
- Monthly regional trend

### Page 3: Provider Deep-Dive

Visuals:

- Provider performance table
- Claim volume versus average cost scatter plot
- Provider monthly trend
- Procedure-category cost breakdown
- Provider risk flag

### Page 4: Patient Risk Segmentation

Visuals:

- Risk-segment donut chart
- Age-group by risk matrix
- High-risk patient table
- Claim frequency versus total cost scatter plot

Recommended slicers:

- Claim date
- Provider state
- Provider
- Provider specialty
- Claim type
- Diagnosis category

---

## Suggested DAX Measures

```DAX
Total Claims =
DISTINCTCOUNT(vw_executive_claims[claim_id])
```

```DAX
Total Billed Amount =
SUM(vw_executive_claims[billed_amount])
```

```DAX
Total Approved Amount =
SUM(vw_executive_claims[approved_amount])
```

```DAX
Average Claim Amount =
AVERAGE(vw_executive_claims[billed_amount])
```

```DAX
Approved Claims =
CALCULATE(
    [Total Claims],
    vw_executive_claims[claim_status] = "Approved"
)
```

```DAX
Claim Approval Rate % =
DIVIDE(
    [Approved Claims],
    [Total Claims],
    0
)
```

```DAX
Rejected Claims =
CALCULATE(
    [Total Claims],
    vw_executive_claims[claim_status] = "Rejected"
)
```

```DAX
Rejection Rate % =
DIVIDE(
    [Rejected Claims],
    [Total Claims],
    0
)
```

```DAX
High Cost Claims =
CALCULATE(
    [Total Claims],
    vw_executive_claims[high_cost_claim_flag] = 1
)
```

---

## Key Business Questions Answered

- How are claim costs changing over time?
- Which regions generate the highest claim cost?
- Which providers have unusually high total or average costs?
- Which individual claims are statistical outliers?
- Which patients have high financial and utilization risk?
- Which diagnosis categories have the fastest YoY cost growth?
- How much of billed cost is approved?
- Which rejection reasons occur most often?
- Where should fraud investigators focus first?

---

## Key Insights to Highlight

### 1. Claim cost is highly skewed

The average billed amount is much higher than the median, showing that a small number of high-cost claims materially influence total expenditure.

### 2. Provider analysis requires context

High provider cost does not automatically indicate fraud. Claim volume, specialty, network status, and historical behavior must be considered.

### 3. Combining SQL and ML improves review prioritization

The SQL Z-score rule is transparent and explainable, while Isolation Forest captures multivariate patterns. Claims flagged by both methods receive the highest priority.

### 4. Patient risk combines frequency and severity

A patient with repeated claims and high cumulative cost represents a different business risk from a patient with one isolated high-cost event.

---

## Production Best Practices Demonstrated

- Unity Catalog volume-based ingestion
- Delta Lake storage
- Versioned Bronze table
- Separate Bronze, Silver, and Gold layers
- Metadata capture
- Defensive duplicate handling
- Data-quality flags instead of silent deletion
- Permanent Gold views
- Window functions for benchmarking
- Minimum provider-history threshold
- Silver-to-Gold reconciliation
- Lightweight and explainable ML
- Power BI-ready analytical objects

---

## Interview Summary

> I built an end-to-end Healthcare Claims Analytics and Fraud Detection Pipeline in Databricks using Python, SQL, Delta Lake, scikit-learn, and Power BI. I ingested 120,000 raw claims into a versioned Bronze Delta table, created SQL-based Silver transformations for cleaning and validation, and developed Gold views for regional trends, provider performance, patient risk, fraud indicators, and diagnosis-level YoY analysis. I also trained a lightweight Isolation Forest model and combined its output with an explainable provider Z-score rule to prioritize suspicious claims. The final analytical views were designed for a four-page Power BI dashboard.

---

## Repository Structure

```text
healthcare-claims-analytics/
│
├── data/
│   └── README.md
│
├── notebooks/
│   ├── 01_bronze_ingestion_python.py
│   ├── 02_silver_cleaning_transformation.sql
│   ├── 03_gold_sql_analytics.sql
│   └── 04_python_analytics_ml.py
│
├── outputs/
│   └── claim_anomaly_scores.csv
│
├── powerbi/
│   └── healthcare_claims_dashboard.pbix
│
├── images/
│   └── dashboard_screenshots/
│
├── requirements.txt
└── README.md
```

---

## How to Run the Project

1. Create or select the Databricks catalog, schema, and volume.
2. Upload the healthcare claims CSV file.
3. Run the Bronze ingestion notebook.
4. Validate the Bronze Delta table.
5. Run the Silver SQL cleaning notebook.
6. Validate the final Silver table and valid-record view.
7. Run the Gold SQL analytics notebook.
8. Reconcile Silver and Gold totals.
9. Run the Python analytics and Isolation Forest notebook.
10. Export or connect the Gold views to Power BI.

---

## Important Note

The data used in this project is synthetic and intended for educational and portfolio purposes.

Fraud and anomaly indicators are investigation signals only. They should not be treated as confirmed fraud without clinical, operational, and policy review.

Patient names and identifiable details should not be displayed in public dashboards or GitHub screenshots.

---

## Author

**Krishna Rathi**

Aspiring Data Analyst | SQL | Python | Power BI | Databricks | Machine Learning
