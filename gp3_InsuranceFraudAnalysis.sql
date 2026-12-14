-- QUESTION 1
-- Run against the supplied insurance.db, which provides stage_claim_data.
PRAGMA foreign_keys = ON;
BEGIN;

CREATE TABLE IF NOT EXISTS policy (
    policy_number INTEGER PRIMARY KEY,
    effective_date TEXT CHECK (effective_date = strftime('%Y-%m-%d', effective_date)),
    agent_type TEXT NOT NULL CHECK (agent_type IN ('Internal', 'External')),
    base_coverage TEXT NOT NULL CHECK (base_coverage IN ('Liability', 'Collision', 'AllPerils')),
    deductible_cents INTEGER NOT NULL CHECK (typeof(deductible_cents) = 'integer' AND deductible_cents >= 0),
    address_change_date TEXT CHECK (address_change_date IS NULL OR address_change_date = strftime('%Y-%m-%d', address_change_date))
);

-- Representative details are intentionally out of scope; only the number is tracked.
CREATE TABLE IF NOT EXISTS representative (
    representative_number INTEGER PRIMARY KEY
);

-- Future-proof: a policy can have multiple drivers, although source currently has one.
CREATE TABLE IF NOT EXISTS driver (
    driver_id INTEGER PRIMARY KEY AUTOINCREMENT,
    policy_number INTEGER NOT NULL,
    driver_rating INTEGER NOT NULL CHECK (typeof(driver_rating) = 'integer' AND driver_rating BETWEEN 1 AND 4),
    birth_date TEXT CHECK (birth_date = strftime('%Y-%m-%d', birth_date)),
    marital_status TEXT NOT NULL CHECK (marital_status IN ('Married', 'Single', 'Divorced', 'Widow')),
    FOREIGN KEY (policy_number) REFERENCES policy(policy_number)
);

-- Each policy can list up to eight vehicles. The driver is assigned to vehicle 1.
CREATE TABLE IF NOT EXISTS vehicle (
    vehicle_id INTEGER PRIMARY KEY AUTOINCREMENT,
    policy_number INTEGER NOT NULL,
    vehicle_slot INTEGER NOT NULL CHECK (vehicle_slot BETWEEN 1 AND 8),
    primary_driver_id INTEGER,
    make TEXT NOT NULL,
    vehicle_category TEXT NOT NULL,
    model_year INTEGER CHECK (model_year IS NULL OR typeof(model_year) = 'integer' AND model_year BETWEEN 1886 AND 2200),
    vehicle_price_cents INTEGER NOT NULL CHECK (typeof(vehicle_price_cents) = 'integer' AND vehicle_price_cents >= 0),
    UNIQUE (policy_number, vehicle_slot),
    FOREIGN KEY (policy_number) REFERENCES policy(policy_number),
    FOREIGN KEY (primary_driver_id) REFERENCES driver(driver_id)
);

-- One claim is filed against one policy and received by one representative.
-- Accident details belong to the claim because one incident is recorded per claim.
CREATE TABLE IF NOT EXISTS claim (
    claim_id INTEGER PRIMARY KEY,
    policy_number INTEGER NOT NULL,
    representative_number INTEGER NOT NULL,
    filed_date TEXT NOT NULL CHECK (filed_date = strftime('%Y-%m-%d', filed_date)),
    incident_date TEXT CHECK (incident_date = strftime('%Y-%m-%d', incident_date)),
    accident_area TEXT NOT NULL CHECK (accident_area IN ('Urban', 'Rural')),
    fault_party TEXT NOT NULL CHECK (fault_party IN ('PolicyHolder', 'ThirdParty')),
    police_report_filed INTEGER NOT NULL CHECK (police_report_filed IN (0, 1)),
    witness_present INTEGER NOT NULL CHECK (witness_present IN (0, 1)),
    supplement_count INTEGER NOT NULL DEFAULT 0 CHECK (typeof(supplement_count) = 'integer' AND supplement_count >= 0),
    FOREIGN KEY (policy_number) REFERENCES policy(policy_number),
    FOREIGN KEY (representative_number) REFERENCES representative(representative_number)
);

-- Legacy records have no claim ID; policy/date combination is unique by assumption.
CREATE TABLE IF NOT EXISTS prior_claim (
    policy_number INTEGER NOT NULL,
    prior_claim_date TEXT NOT NULL CHECK (prior_claim_date = strftime('%Y-%m-%d', prior_claim_date)),
    PRIMARY KEY (policy_number, prior_claim_date),
    FOREIGN KEY (policy_number) REFERENCES policy(policy_number)
);

-- A claim has zero or one payment case; case exists only once payment processing begins.
-- Status/amount may be NULL until established. Fraud=1 is permitted for Paid or Denied.
CREATE TABLE IF NOT EXISTS payment_case (
    case_id INTEGER PRIMARY KEY AUTOINCREMENT,
    claim_id INTEGER NOT NULL UNIQUE,
    payment_amount_cents INTEGER CHECK (payment_amount_cents IS NULL OR (typeof(payment_amount_cents) = 'integer' AND payment_amount_cents >= 0)),
    payment_status TEXT CHECK (payment_status IN ('Pending', 'Paid', 'Denied')),
    fraud_found INTEGER NOT NULL DEFAULT 0 CHECK (fraud_found IN (0, 1)),
    FOREIGN KEY (claim_id) REFERENCES claim(claim_id),
    CHECK (fraud_found = 0 OR payment_status IN ('Paid', 'Denied'))
);

CREATE INDEX IF NOT EXISTS idx_driver_policy ON driver(policy_number);
CREATE INDEX IF NOT EXISTS idx_vehicle_primary_driver ON vehicle(primary_driver_id);
CREATE INDEX IF NOT EXISTS idx_claim_policy ON claim(policy_number);
CREATE INDEX IF NOT EXISTS idx_claim_representative ON claim(representative_number);
CREATE INDEX IF NOT EXISTS idx_claim_incident_date ON claim(incident_date);
CREATE INDEX IF NOT EXISTS idx_payment_status_fraud ON payment_case(payment_status, fraud_found);

INSERT INTO policy (policy_number, effective_date, agent_type, base_coverage,
                    deductible_cents, address_change_date)
SELECT POLICYNUM, DATE(POLICYDATE), AGENTTYPE, BASEPOLICY,
       100 * CAST(REPLACE(DEDUCTIBLE, 'Deductible:', '') AS INTEGER),
       DATE(NULLIF(ADDRESSCHANGEDATE, '1900-01-01'))
FROM stage_claim_data
WHERE NOT EXISTS (
    SELECT 1 FROM policy AS p WHERE p.policy_number = POLICYNUM
);

INSERT INTO representative (representative_number)
SELECT DISTINCT REPNUMBER
FROM stage_claim_data
WHERE REPNUMBER NOT IN (SELECT representative_number FROM representative);

INSERT INTO driver (policy_number, driver_rating, birth_date, marital_status)
SELECT POLICYNUM, DRIVERRATING, DATE(DRIVERDOB), MARITALSTATUS
FROM stage_claim_data
WHERE NOT EXISTS (
    SELECT 1 FROM driver AS d WHERE d.policy_number = POLICYNUM
);

WITH source_vehicles (policy_number, vehicle_slot, make, category, model_year, price) AS (
    SELECT POLICYNUM, 1, MAKE, VEHICLECATEGORY, VEHICLEYEAR, VEHICLEPRICEAMT
    FROM stage_claim_data WHERE MAKE IS NOT NULL
    UNION ALL
    SELECT POLICYNUM, 2, MAKE_2, VEHICLECATEGORY_2, VEHICLEYEAR_2, VEHICLEPRICEAMT_2
    FROM stage_claim_data WHERE MAKE_2 IS NOT NULL
    UNION ALL
    SELECT POLICYNUM, 3, MAKE_3, VEHICLECATEGORY_3, VEHICLEYEAR_3, VEHICLEPRICEAMT_3
    FROM stage_claim_data WHERE MAKE_3 IS NOT NULL
    UNION ALL
    SELECT POLICYNUM, 4, MAKE_4, VEHICLECATEGORY_4, VEHICLEYEAR_4, VEHICLEPRICEAMT_4
    FROM stage_claim_data WHERE MAKE_4 IS NOT NULL
    UNION ALL
    SELECT POLICYNUM, 5, MAKE_5, VEHICLECATEGORY_5, VEHICLEYEAR_5, VEHICLEPRICEAMT_5
    FROM stage_claim_data WHERE MAKE_5 IS NOT NULL
    UNION ALL
    SELECT POLICYNUM, 6, MAKE_6, VEHICLECATEGORY_6, VEHICLEYEAR_6, VEHICLEPRICEAMT_6
    FROM stage_claim_data WHERE MAKE_6 IS NOT NULL
    UNION ALL
    SELECT POLICYNUM, 7, MAKE_7, VEHICLECATEGORY_7, VEHICLEYEAR_7, VEHICLEPRICEAMT_7
    FROM stage_claim_data WHERE MAKE_7 IS NOT NULL
    UNION ALL
    SELECT POLICYNUM, 8, MAKE_8, VEHICLECATEGORY_8, VEHICLEYEAR_8, VEHICLEPRICEAMT_8
    FROM stage_claim_data WHERE MAKE_8 IS NOT NULL
)
INSERT INTO vehicle (policy_number, vehicle_slot, primary_driver_id, make,
                     vehicle_category, model_year, vehicle_price_cents)
SELECT v.policy_number, v.vehicle_slot, d.driver_id, v.make, v.category,
       CAST(v.model_year AS INTEGER), CAST(ROUND(100.0 * v.price) AS INTEGER)
FROM source_vehicles AS v
LEFT JOIN driver AS d ON d.policy_number = v.policy_number AND v.vehicle_slot = 1
WHERE NOT EXISTS (
    SELECT 1 FROM vehicle AS existing
    WHERE existing.policy_number = v.policy_number AND existing.vehicle_slot = v.vehicle_slot
);

INSERT INTO claim (claim_id, policy_number, representative_number, filed_date, incident_date,
                   accident_area, fault_party, police_report_filed, witness_present, supplement_count)
SELECT CLAIMID, POLICYNUM, REPNUMBER, COALESCE(DATE(CLAIMDATE), '1900-01-01'),
       DATE(NULLIF(INCIDENTDATE, '1900-01-01')), ACCIDENTAREA, FAULT,
       POLICEREPORTFILED = 'Yes', WITNESSPRESENT = 'Yes', SUPPLIMENTS
FROM stage_claim_data
WHERE NOT EXISTS (
    SELECT 1 FROM claim AS c WHERE c.claim_id = CLAIMID
);

WITH source_prior_claims (policy_number, prior_claim_date) AS (
    SELECT POLICYNUM, PRIORCLAIMDATE1
    FROM stage_claim_data WHERE PRIORCLAIMDATE1 IS NOT NULL
    UNION ALL
    SELECT POLICYNUM, PRIORCLAIMDATE2
    FROM stage_claim_data WHERE PRIORCLAIMDATE2 IS NOT NULL
    UNION ALL
    SELECT POLICYNUM, PRIORCLAIMDATE3
    FROM stage_claim_data WHERE PRIORCLAIMDATE3 IS NOT NULL
    UNION ALL
    SELECT POLICYNUM, PRIORCLAIMDATE4
    FROM stage_claim_data WHERE PRIORCLAIMDATE4 IS NOT NULL
    UNION ALL
    SELECT POLICYNUM, PRIORCLAIMDATE5
    FROM stage_claim_data WHERE PRIORCLAIMDATE5 IS NOT NULL
    UNION ALL
    SELECT POLICYNUM, PRIORCLAIMDATE6
    FROM stage_claim_data WHERE PRIORCLAIMDATE6 IS NOT NULL
    UNION ALL
    SELECT POLICYNUM, PRIORCLAIMDATE7
    FROM stage_claim_data WHERE PRIORCLAIMDATE7 IS NOT NULL
    UNION ALL
    SELECT POLICYNUM, PRIORCLAIMDATE8
    FROM stage_claim_data WHERE PRIORCLAIMDATE8 IS NOT NULL
)
INSERT INTO prior_claim (policy_number, prior_claim_date)
SELECT DISTINCT p.policy_number, p.prior_claim_date
FROM source_prior_claims AS p
WHERE NOT EXISTS (
    SELECT 1 FROM prior_claim AS existing
    WHERE existing.policy_number = p.policy_number AND existing.prior_claim_date = p.prior_claim_date
);

INSERT INTO payment_case (claim_id, payment_amount_cents, payment_status, fraud_found)
SELECT CLAIMID, CAST(ROUND(100.0 * PAYMENTAMT) AS INTEGER), 'Paid', FRAUDFOUND = 'Yes'
FROM stage_claim_data
WHERE PAYMENTAMT IS NOT NULL AND NOT EXISTS (
    SELECT 1 FROM payment_case AS pc WHERE pc.claim_id = CLAIMID
);

CREATE VIEW IF NOT EXISTS fraud_claim_detail AS
WITH claim_factors AS (
    SELECT c.claim_id, c.filed_date, SUBSTR(c.filed_date, 1, 7) AS claim_month,
           p.base_coverage, p.deductible_cents / 100.0 AS deductible,
           c.fault_party AS fault, c.accident_area, d.marital_status,
           v.vehicle_category AS primary_vehicle_category,
           JULIANDAY(c.filed_date) - JULIANDAY(c.incident_date) AS incident_claim_days,
           JULIANDAY(c.filed_date) - JULIANDAY(p.effective_date) AS policy_claim_days,
           JULIANDAY(c.filed_date) - JULIANDAY(p.address_change_date) AS address_change_days,
           CAST(STRFTIME('%Y', c.filed_date) AS INTEGER)
               - CAST(STRFTIME('%Y', d.birth_date) AS INTEGER)
               - (STRFTIME('%m-%d', c.filed_date) < STRFTIME('%m-%d', d.birth_date))
               AS driver_age,
           COALESCE(pc.fraud_found, 0) AS fraud_found,
           CASE WHEN pc.fraud_found = 1 THEN pc.payment_amount_cents ELSE 0 END
               AS fraud_loss_cents
    FROM claim AS c
    JOIN policy AS p ON p.policy_number = c.policy_number
    LEFT JOIN vehicle AS v ON v.policy_number = c.policy_number AND v.vehicle_slot = 1
    LEFT JOIN driver AS d ON d.driver_id = v.primary_driver_id
    LEFT JOIN payment_case AS pc ON pc.claim_id = c.claim_id
    WHERE c.filed_date >= '2023-01-01'
)
SELECT claim_factors.*,
       CASE WHEN incident_claim_days IS NULL THEN 'No Incident Date'
            WHEN incident_claim_days < 5 THEN '0-4' ELSE '5+' END AS incident_claim_days_group,
       CASE WHEN policy_claim_days IS NULL THEN NULL
            WHEN policy_claim_days <= 60 THEN '0-60'
            WHEN policy_claim_days <= 180 THEN '61-180'
            WHEN policy_claim_days <= 365 THEN '181-365'
            WHEN policy_claim_days <= 730 THEN '366-730'
            ELSE '731+' END AS policy_claim_days_group,
       CASE WHEN address_change_days IS NULL THEN 'No Address Change'
            WHEN address_change_days <= 30 THEN '0-30'
            WHEN address_change_days <= 90 THEN '31-90'
            ELSE '91+' END AS address_change_days_group,
       CASE WHEN driver_age IS NULL THEN NULL
            WHEN driver_age <= 19 THEN 'Teen'
            WHEN driver_age <= 25 THEN 'Young Adult'
            WHEN driver_age <= 59 THEN 'Adult'
            ELSE 'Senior' END AS driver_age_group
FROM claim_factors;

CREATE VIEW IF NOT EXISTS fraud_analysis_period AS
SELECT 1 + 12 * (CAST(STRFTIME('%Y', MAX(filed_date)) AS INTEGER) - 2023)
         + CAST(STRFTIME('%m', MAX(filed_date)) AS INTEGER) - 1 AS months
FROM fraud_claim_detail;

COMMIT;

-- QUESTION 2
SELECT base_coverage,
       COUNT(*) AS claims,
       SUM(fraud_found) AS fraud_claims,
       ROUND(100.0 * SUM(fraud_found) / COUNT(*), 2) AS fraud_rate,
       ROUND(1.0 * (COUNT(*) - SUM(fraud_found)) / NULLIF(SUM(fraud_found), 0), 2) AS fraud_fp,
       CAST(ROUND(SUM(fraud_loss_cents) / (100.0 * (SELECT months FROM fraud_analysis_period))) AS INTEGER)
           AS avg_monthly_fraud_losses
FROM fraud_claim_detail
GROUP BY base_coverage
ORDER BY base_coverage;

-- QUESTION 3
SELECT COUNT(*) AS claims,
       CAST(ROUND(1.0 * COUNT(*) / (SELECT months FROM fraud_analysis_period)) AS INTEGER) AS avg_monthly_cases,
       SUM(fraud_found) AS fraud_claims,
       ROUND(100.0 * SUM(fraud_found) / COUNT(*), 2) AS fraud_rate,
       ROUND(1.0 * (COUNT(*) - SUM(fraud_found)) / NULLIF(SUM(fraud_found), 0), 2) AS fraud_fp,
       CAST(ROUND(SUM(fraud_loss_cents) / (100.0 * (SELECT months FROM fraud_analysis_period))) AS INTEGER)
           AS avg_monthly_fraud_losses
FROM fraud_claim_detail
WHERE base_coverage = 'AllPerils';

-- QUESTION 4
-- Cap reviews each month, then apply the overall share worked to total fraud losses.
WITH monthly_flags AS (
    SELECT claim_month, COUNT(*) AS claims, SUM(fraud_found) AS fraud_claims,
           SUM(fraud_loss_cents) AS fraud_loss_cents
    FROM fraud_claim_detail
    WHERE base_coverage = 'AllPerils'
    GROUP BY claim_month
),
monthly_reviews AS (
    SELECT claims, MIN(claims, 200) AS cases_worked, fraud_claims, fraud_loss_cents
    FROM monthly_flags
)
SELECT SUM(claims) AS claims,
       SUM(cases_worked) AS cases_worked,
       SUM(claims - cases_worked) AS cases_not_worked,
       CAST(ROUND(1.0 * SUM(cases_worked) / (SELECT months FROM fraud_analysis_period)) AS INTEGER)
           AS avg_monthly_cases_worked,
       SUM(fraud_claims) AS fraud_claims,
       ROUND(100.0 * SUM(fraud_claims) / SUM(claims), 2) AS fraud_rate,
       ROUND(1.0 * (SUM(claims) - SUM(fraud_claims)) / NULLIF(SUM(fraud_claims), 0), 2)
           AS fraud_fp,
       CAST(ROUND(SUM(fraud_loss_cents) * (1.0 * SUM(cases_worked) / NULLIF(SUM(claims), 0))
                  / (100.0 * (SELECT months FROM fraud_analysis_period))) AS INTEGER) AS avg_monthly_fraud_loss_avoidance
FROM monthly_reviews;

-- QUESTION 5
-- Cap reviews each month, then apply the overall share worked to total fraud losses.
WITH monthly_flags AS (
    SELECT claim_month, COUNT(*) AS claims, SUM(fraud_found) AS fraud_claims,
           SUM(fraud_loss_cents) AS fraud_loss_cents
    FROM fraud_claim_detail
    WHERE policy_claim_days_group = '0-60'
       OR address_change_days_group IN ('0-30', '31-90')
       OR (
           policy_claim_days < 731
           AND (
               (base_coverage = 'Collision' AND marital_status = 'Single'
                AND incident_claim_days_group IN ('0-4', '5+'))
               OR (base_coverage = 'AllPerils' AND marital_status = 'Single'
                   AND incident_claim_days_group IN ('0-4', '5+'))
               OR (base_coverage = 'AllPerils' AND marital_status = 'Married'
                   AND incident_claim_days_group = '5+')
           )
       )
    GROUP BY claim_month
),
monthly_reviews AS (
    SELECT claims, MIN(claims, 200) AS cases_worked, fraud_claims, fraud_loss_cents
    FROM monthly_flags
)
SELECT SUM(claims) AS claims,
       SUM(cases_worked) AS cases_worked,
       SUM(claims - cases_worked) AS cases_not_worked,
       CAST(ROUND(1.0 * SUM(cases_worked) / (SELECT months FROM fraud_analysis_period)) AS INTEGER)
           AS avg_monthly_cases_worked,
       SUM(fraud_claims) AS fraud_claims,
       ROUND(100.0 * SUM(fraud_claims) / SUM(claims), 2) AS fraud_rate,
       ROUND(1.0 * (SUM(claims) - SUM(fraud_claims)) / NULLIF(SUM(fraud_claims), 0), 2)
           AS fraud_fp,
       CAST(ROUND(SUM(fraud_loss_cents) * (1.0 * SUM(cases_worked) / NULLIF(SUM(claims), 0))
                  / (100.0 * (SELECT months FROM fraud_analysis_period))) AS INTEGER) AS avg_monthly_fraud_loss_avoidance
FROM monthly_reviews;
