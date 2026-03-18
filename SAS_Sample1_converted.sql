/*====================================================================
  File:    SAS_Sample1_converted.sql
  Source:  SAS_Sample1.sas
  Domain:  Comprehensive SAS Feature Demonstration
  Target:  Snowflake

  Purpose:
    Converts the SAS "Mega Program" demonstrating ~25 tables using
    SASHELP datasets.  Many SAS features (ODS, PROC REG, PROC GLM,
    PROC CORR, PROC SGPLOT, etc.) are statistical/visualization
    procedures with no direct SQL equivalent.  This conversion
    covers the DATA step transformations, SQL joins, aggregations,
    and SCD Type 2 logic.

  Scope of Conversion:
    CONVERTED (data transformations):
      - Table 3:  CLASS_TRANSFORMED (feature engineering from SASHELP.CLASS)
      - Table 5/6: SCD Type 2 master + changes (SASHELP.APPLIANC)
      - Table 7:  Hash lookup (BWEIGHT + CLASS_STATS)
      - Table 8:  Cars-Class cross join (PROC SQL)
      - Table 9:  Baseball stats summary (PROC SQL)
      - Table 10: Final_ETL_V1 (cars efficiency)
      - Table 11: Sorted cars
      - Table 12: Car means (PROC MEANS)
      - Table 13: Class summary (PROC SUMMARY)
      - Table 15: Appliance transposed (PROC TRANSPOSE)

    NOT CONVERTED (statistical/visualization/reporting):
      - Table 14: PROC FREQ (frequency table — run ad hoc)
      - Table 16: PROC REG (regression)
      - Table 17: PROC GLM (general linear model)
      - Table 18: PROC CORR (correlation)
      - Table 19: PROC UNIVARIATE (distribution stats)
      - Table 20: PROC REPORT (display)
      - Table 21: PROC TABULATE (cross-tab display)
      - Tables 22-23: PROC SGPLOT/SGPANEL (graphs)
      - Table 24: Macro validation (conditional logic)
      - Table 25: PROC DATASETS / PROC CONTENTS (metadata)
      - Lines 512-703: SAS log output (not code)

  SAS Library Mapping:
    SASHELP       → RAW schema (pre-loaded reference data)
    WORK          → STAGING schema
    PERM_LIB      → ANALYTICS schema

  RAW Tables Expected (mirrors SASHELP datasets):
    RAW.CLASS     (Name, Sex, Age, Height, Weight)
    RAW.CARS      (Make, Model, Type, Origin, DriveTrain,
                   MSRP, Invoice, EngineSize, Cylinders,
                   Horsepower, MPG_City, MPG_Highway, Weight,
                   Wheelbase, Length)
    RAW.APPLIANC  (cycle, units_1..units_10)
    RAW.BASEBALL  (Name, Team, League, Position, nAtBat, nHits,
                   Salary, ...)
    RAW.BWEIGHT   (Weight, MomAge, CigsPerDay, MomWtGain, ...)

  Conversion Notes:
    - SAS PUT(var, fmt.) for display → omitted (display only)
    - SAS FORMAT statements → not needed in Snowflake
    - SAS PROPCASE() → INITCAP()
    - SAS CATX() → CONCAT_WS()
    - SAS COMPRESS(var,' ','ap') → REGEXP_REPLACE()
    - SAS IFC/IFN → CASE or IFF()
    - SAS ANYALPHA/ANYDIGIT → REGEXP
    - SAS INTNX('year',...,-Age) → DATEADD('year', -Age, ...)
    - SAS INTCK('year',...) → DATEDIFF('year', ...)
====================================================================*/

-- ============================================================
-- Table 3: CLASS_TRANSFORMED
-- Feature engineering on CLASS dataset
-- ============================================================
CREATE OR REPLACE TABLE STAGING.CLASS_TRANSFORMED AS
SELECT
    NAME                                                        AS STUDENT_NAME,
    WEIGHT                                                      AS WEIGHT_LBS,
    HEIGHT,

    -- Full name: "LASTNAME, Firstname"
    CONCAT_WS(', ', UPPER(SPLIT_PART(NAME, ' ', 2)),
                     INITCAP(SPLIT_PART(NAME, ' ', 1)))        AS FULL_NAME,

    -- Weight conversions
    ROUND(WEIGHT / 2.20462, 1)                                 AS WEIGHT_KG,
    LN(WEIGHT)                                                  AS LOG_WEIGHT,
    EXP(ROUND(WEIGHT / 2.20462, 1) * 0.05)                    AS EXP_WEIGHT,

    -- Statistical across variables
    (AGE + HEIGHT + WEIGHT)                                     AS TOTAL_MEASURE,
    (AGE + HEIGHT + WEIGHT) / 3.0                              AS MEAN_MEASURE,
    GREATEST(AGE, HEIGHT, WEIGHT)                               AS MAX_MEASURE,

    -- Date derivations
    CURRENT_DATE()                                              AS CURRENT_DATE_VAL,
    DATEADD('year', -AGE, CURRENT_DATE())                      AS DOB,
    AGE                                                         AS YEARS_SINCE_DOB,
    YEAR(DATEADD('year', -AGE, CURRENT_DATE()))                AS BIRTH_YEAR,

    -- Height category (not defined in SAS but referenced)
    CASE
        WHEN HEIGHT < 55 THEN 'Short'
        WHEN HEIGHT < 65 THEN 'Medium'
        ELSE 'Tall'
    END                                                         AS HEIGHT_CATEGORY,

    -- Teen status (conditional logic)
    CASE
        WHEN AGE IN (11, 13, 14) AND SEX = 'F' THEN 'High Interest'
        WHEN AGE = 12 OR SEX = 'M' THEN 'Medium Interest'
        ELSE 'Low Interest'
    END                                                         AS TEEN_STATUS,

    -- Gender display
    CASE WHEN SEX = 'M' THEN 'BOY' ELSE 'GIRL' END            AS GENDER_DISPLAY,

    -- Weight check
    CASE WHEN WEIGHT > 100 THEN 1 ELSE 0 END                  AS WEIGHT_CHECK,

    -- Validation flag
    CASE
        WHEN REGEXP_LIKE(NAME, '[A-Za-z]') THEN 'Valid'
        ELSE 'Error Name'
    END                                                         AS VALIDATION_FLAG

FROM RAW.CLASS;

-- ============================================================
-- Tables 5/6: SCD TYPE 2 IMPLEMENTATION
-- Simulates slowly-changing dimension logic from SASHELP.APPLIANC
-- ============================================================

-- Historical data
CREATE OR REPLACE TABLE STAGING.APPLIANCE_HIST AS
SELECT
    ROW_NUMBER() OVER (ORDER BY CYCLE)                         AS ID,
    CYCLE,
    UNITS_1, UNITS_2, UNITS_3, UNITS_4, UNITS_5,
    UNITS_6, UNITS_7, UNITS_8, UNITS_9, UNITS_10,
    DATEADD('month', CYCLE - 1, DATE '2020-01-01')            AS EFFECTIVE_DATE
FROM RAW.APPLIANC;

-- SCD Type 2 Master: track changes with effective dates
CREATE OR REPLACE TABLE STAGING.APPLIANCE_SCD_MASTER AS
WITH last_cycle AS (
    SELECT MAX(CYCLE) AS MAX_CYCLE FROM STAGING.APPLIANCE_HIST
),
-- Staging: simulated changes (ID=3 gets 10% increase, ID=100 is new)
stage AS (
    SELECT
        h.ID,
        h.CYCLE + 1                                             AS STAGE_CYCLE,
        h.UNITS_1 * 1.10                                       AS STAGE_UNITS_1,
        DATEADD('month', 1, h.EFFECTIVE_DATE)                  AS STAGE_DATE
    FROM STAGING.APPLIANCE_HIST h
    CROSS JOIN last_cycle lc
    WHERE h.CYCLE = lc.MAX_CYCLE AND h.ID = 3

    UNION ALL

    SELECT
        100                                                     AS ID,
        lc.MAX_CYCLE + 1                                        AS STAGE_CYCLE,
        500                                                     AS STAGE_UNITS_1,
        DATEADD('month', 1, (
            SELECT MAX(EFFECTIVE_DATE) FROM STAGING.APPLIANCE_HIST
            WHERE CYCLE = lc.MAX_CYCLE
        ))                                                      AS STAGE_DATE
    FROM last_cycle lc
),
-- Detect changes vs history
merged AS (
    SELECT
        s.ID,
        s.STAGE_CYCLE                                           AS CYCLE,
        s.STAGE_UNITS_1                                         AS CURRENT_UNITS,
        s.STAGE_DATE,
        h.UNITS_1                                               AS OLD_UNITS_1,
        h.EFFECTIVE_DATE                                        AS OLD_EFFECTIVE_DATE,
        CASE WHEN h.ID IS NULL THEN 'NEW'
             WHEN s.STAGE_UNITS_1 != h.UNITS_1 THEN 'CHANGED'
             ELSE 'UNCHANGED'
        END                                                     AS SCD_ACTION
    FROM stage s
    LEFT JOIN STAGING.APPLIANCE_HIST h
        ON s.ID = h.ID
        AND h.CYCLE = (SELECT MAX(CYCLE) FROM STAGING.APPLIANCE_HIST WHERE ID = s.ID)
)
-- Output: new and changed records with SCD metadata
SELECT
    ID,
    CYCLE,
    CURRENT_UNITS,
    STAGE_DATE                                                  AS SCD_START_DATE,
    DATE '9999-12-31'                                           AS SCD_END_DATE,
    1                                                           AS SCD_IS_CURRENT,
    SCD_ACTION
FROM merged;

-- SCD Changes log
CREATE OR REPLACE TABLE STAGING.SCD_CHANGES AS
SELECT * FROM STAGING.APPLIANCE_SCD_MASTER
WHERE SCD_ACTION IN ('CHANGED', 'NEW');

-- ============================================================
-- Table 7: HASH TABLE LOOKUP (BWEIGHT + CLASS_STATS)
-- ============================================================
CREATE OR REPLACE TABLE STAGING.CLASS_STATS AS
SELECT
    YEARS_SINCE_DOB                                             AS AGE,
    AVG(HEIGHT)                                                 AS MEAN_HEIGHT,
    AVG(WEIGHT_LBS)                                             AS MEAN_WEIGHT
FROM STAGING.CLASS_TRANSFORMED
GROUP BY YEARS_SINCE_DOB;

CREATE OR REPLACE TABLE STAGING.BWEIGHT_HASH_LOOKUP AS
SELECT
    b.*,
    -- Conditional lookup age
    CASE WHEN b.MOMAGE > 30 THEN 16 ELSE 12 END               AS LOOKUP_AGE,
    cs.MEAN_HEIGHT                                              AS CLASS_MEAN_HEIGHT,
    cs.MEAN_WEIGHT                                              AS CLASS_MEAN_WEIGHT,
    CASE WHEN cs.AGE IS NOT NULL THEN 'Y' ELSE 'N' END        AS MATCH_FLAG
FROM RAW.BWEIGHT b
LEFT JOIN STAGING.CLASS_STATS cs
    ON CASE WHEN b.MOMAGE > 30 THEN 16 ELSE 12 END = cs.AGE;

-- ============================================================
-- Table 8: CARS-CLASS CROSS JOIN
-- ============================================================
CREATE OR REPLACE TABLE STAGING.CARS_CLASS_JOIN AS
SELECT
    a.MAKE,
    a.MODEL,
    a.HORSEPOWER,
    b.STUDENT_NAME,
    b.TEEN_STATUS,
    b.BIRTH_YEAR,
    b.WEIGHT_KG,
    COUNT(a.MODEL) OVER (PARTITION BY a.MAKE)                  AS TOTAL_MODELS_BY_MAKE,
    AVG(a.MSRP) OVER (PARTITION BY a.MAKE)                    AS AVERAGE_MSRP_BY_MAKE
FROM RAW.CARS a
CROSS JOIN STAGING.CLASS_TRANSFORMED b
WHERE a.ORIGIN IN ('USA', 'Europe')
  AND b.BIRTH_YEAR > 1990
QUALIFY TOTAL_MODELS_BY_MAKE > 1
ORDER BY a.MAKE, b.WEIGHT_KG DESC;

-- ============================================================
-- Table 9: BASEBALL STATS SUMMARY
-- ============================================================
CREATE OR REPLACE TABLE STAGING.BASEBALL_STATS_SUMMARY AS
SELECT
    TEAM,
    LEAGUE,
    LEFT(POSITION, 3)                                           AS POS_CODE,
    COUNT(NAME)                                                 AS TOTAL_PLAYERS,
    SUM(SALARY)                                                 AS TOTAL_SALARY,
    AVG(SALARY)                                                 AS MEAN_SALARY,
    MIN(NATBAT)                                                 AS MIN_ATBATS,
    MAX(NHITS)                                                  AS MAX_HITS,
    CASE
        WHEN MAX(NHITS) > 150 THEN 'High Performer'
        WHEN MAX(NHITS) > 100 THEN 'Medium Performer'
        ELSE 'Low Performer'
    END                                                         AS PERFORMANCE_CATEGORY
FROM RAW.BASEBALL
WHERE NATBAT IS NOT NULL
GROUP BY TEAM, LEAGUE, POS_CODE
ORDER BY TOTAL_SALARY DESC;

-- ============================================================
-- Table 10: FINAL_ETL_V1 (Cars Efficiency)
-- ============================================================
CREATE OR REPLACE TABLE STAGING.FINAL_ETL_V1 AS
SELECT
    MAKE,
    ORIGIN,
    MPG_CITY,
    MODEL,
    HORSEPOWER,
    MSRP,
    (HORSEPOWER / NULLIF(MPG_CITY, 0))                         AS EFFICIENCY_RATIO
FROM RAW.CARS
WHERE HORSEPOWER IS NOT NULL;

-- ============================================================
-- Table 11: SORTED CARS
-- ============================================================
CREATE OR REPLACE TABLE STAGING.SORTED_CARS AS
SELECT *
FROM STAGING.FINAL_ETL_V1
ORDER BY MAKE, EFFICIENCY_RATIO DESC;

-- ============================================================
-- Table 12: CAR MEANS (mirrors PROC MEANS)
-- ============================================================
CREATE OR REPLACE TABLE ANALYTICS.CAR_MEANS AS
SELECT
    MAKE,
    ORIGIN,
    SUM(MSRP)                                                   AS SUM_MSRP,
    AVG(MSRP)                                                   AS MEAN_MSRP,
    STDDEV(HORSEPOWER)                                          AS STDDEV_HP,
    MAX(EFFICIENCY_RATIO)                                       AS MAX_EFFICIENCY
FROM STAGING.SORTED_CARS
GROUP BY MAKE, ORIGIN;

-- ============================================================
-- Table 13: CLASS SUMMARY (mirrors PROC SUMMARY)
-- ============================================================
CREATE OR REPLACE TABLE ANALYTICS.CLASS_SUMMARY_REPORT AS
SELECT
    GENDER_DISPLAY,
    TEEN_STATUS,
    COUNT(*)                                                    AS N,
    SUM(WEIGHT_LBS)                                             AS SUM_WEIGHT,
    AVG(WEIGHT_LBS)                                             AS MEAN_WEIGHT,
    SUM(HEIGHT)                                                 AS SUM_HEIGHT,
    AVG(HEIGHT)                                                 AS MEAN_HEIGHT
FROM STAGING.CLASS_TRANSFORMED
GROUP BY GENDER_DISPLAY, TEEN_STATUS;

-- ============================================================
-- Table 15: APPLIANCE TRANSPOSED (mirrors PROC TRANSPOSE)
-- ============================================================
CREATE OR REPLACE TABLE STAGING.APPLIANCE_TRANSPOSED AS
SELECT
    CYCLE,
    'UNITS_1' AS UNIT_VARIABLE, UNITS_1 AS UNIT_VALUE FROM RAW.APPLIANC
UNION ALL
SELECT CYCLE, 'UNITS_2', UNITS_2 FROM RAW.APPLIANC
UNION ALL
SELECT CYCLE, 'UNITS_3', UNITS_3 FROM RAW.APPLIANC
UNION ALL
SELECT CYCLE, 'UNITS_4', UNITS_4 FROM RAW.APPLIANC;

-- ============================================================
-- Notes on non-converted sections:
--
-- PROC FREQ (Table 14): Run ad hoc:
--   SELECT LEAGUE, PERFORMANCE_CATEGORY, COUNT(*) AS FREQUENCY
--   FROM STAGING.BASEBALL_STATS_SUMMARY
--   GROUP BY LEAGUE, PERFORMANCE_CATEGORY;
--
-- PROC REG/GLM/CORR/UNIVARIATE (Tables 16-19):
--   Statistical modeling — use Snowpark ML, dbt metrics, or
--   external tools (Python, R) connected via Snowflake connector.
--
-- PROC REPORT/TABULATE/SGPLOT (Tables 20-23):
--   Reporting and visualization — use Snowsight dashboards,
--   Tableau, or Power BI connected to Snowflake.
--
-- Lines 512-703 of the source file are SAS log output
--   (NOTE: PROCEDURE ... used), not executable code.
-- ============================================================
