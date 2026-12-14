-- MSBA 504 GP4 Hackathon | SQLite
-- Run the complete script against insurance.db (or the grader database).
-- The supplied database provides stage_claim_data.

-- STEP 1: Create a claim-grain table for the investigation workflow.
BEGIN;

CREATE TABLE IF NOT EXISTS gp4_claim (
    claim_id INTEGER PRIMARY KEY,
    filed_date TEXT,
    coverage TEXT,
    fault TEXT,
    incident_date TEXT,
    policy_date TEXT,
    address_change_date TEXT,
    marital_status TEXT,
    fraud_found TEXT,
    payment_amount REAL
);

-- STEP 2: Load the supplied claims. Rebuild the snapshot on each run.
DELETE FROM gp4_claim;

INSERT INTO gp4_claim (
    claim_id, filed_date, coverage, fault, incident_date, policy_date,
    address_change_date, marital_status, fraud_found, payment_amount
)
SELECT CLAIMID, DATE(CLAIMDATE), BASEPOLICY, FAULT,
       DATE(NULLIF(INCIDENTDATE, '1900-01-01')),
       DATE(NULLIF(POLICYDATE, '1900-01-01')),
       DATE(NULLIF(ADDRESSCHANGEDATE, '1900-01-01')),
       MARITALSTATUS, FRAUDFOUND, PAYMENTAMT
FROM stage_claim_data;

-- STEP 3: Derive claim-time risk groups and historical loss.
DROP VIEW IF EXISTS gp4_claim_features;

CREATE VIEW gp4_claim_features AS
WITH elapsed AS (
    SELECT gp4_claim.*,
           JULIANDAY(filed_date) - JULIANDAY(incident_date) AS reporting_days,
           JULIANDAY(filed_date) - JULIANDAY(policy_date) AS policy_days,
           JULIANDAY(filed_date) - JULIANDAY(address_change_date) AS address_days
    FROM gp4_claim
    WHERE filed_date IS NOT NULL
)
SELECT claim_id, filed_date, SUBSTR(filed_date, 1, 7) AS claim_month,
       COALESCE(coverage, 'Unknown') AS coverage,
       COALESCE(fault, 'Unknown') AS fault,
       CASE WHEN reporting_days IS NULL OR reporting_days < 0 THEN 'Unknown'
            WHEN reporting_days < 5 THEN '0-4 days'
            ELSE '5+ days' END AS reporting_group,
       CASE WHEN policy_days IS NULL OR policy_days < 0 THEN 'Unknown'
            WHEN policy_days <= 60 THEN '0-60 days'
            WHEN policy_days <= 730 THEN '61-730 days'
            ELSE '731+ days' END AS policy_group,
       CASE WHEN address_days BETWEEN 0 AND 90 THEN 'Recent'
            ELSE 'Older or unavailable' END AS address_group,
       CASE WHEN marital_status IN ('Married', 'Single') THEN marital_status
            ELSE 'Other or unavailable' END AS marital_group,
       CASE WHEN fraud_found = 'Yes' THEN payment_amount
            WHEN fraud_found = 'No' THEN 0.0 END AS observed_loss
FROM elapsed;

COMMIT;

-- STEP 4: Estimate expected avoided loss in dollars per claim from 2023.
-- Small groups borrow strength from broader groups. Current claim outcomes
-- and payment amounts never enter current claim scores.
WITH
historical_groups AS (
    SELECT coverage, fault, reporting_group, policy_group, address_group, marital_group,
           COUNT(*) AS n, SUM(observed_loss) AS total_loss
    FROM gp4_claim_features
    WHERE filed_date >= '2023-01-01'
      AND filed_date <  '2024-01-01'
      AND observed_loss IS NOT NULL
    GROUP BY coverage, fault, reporting_group, policy_group, address_group, marital_group
),
-- Aggregates from the supplied 2023 insurance.db. Used only when the
-- evaluation database contains no labeled 2023 claims.
historical_snapshot (coverage, fault, reporting_group, policy_group, address_group, marital_group, n, total_loss) AS (
    VALUES
        ('AllPerils', 'PolicyHolder', '0-4 days', '0-60 days', 'Older or unavailable', 'Married', 20, 25150.0),
        ('AllPerils', 'PolicyHolder', '0-4 days', '0-60 days', 'Older or unavailable', 'Single', 14, 124250.0),
        ('AllPerils', 'PolicyHolder', '0-4 days', '61-730 days', 'Older or unavailable', 'Married', 558, 1002000.0),
        ('AllPerils', 'PolicyHolder', '0-4 days', '61-730 days', 'Older or unavailable', 'Other or unavailable', 9, 40170.0),
        ('AllPerils', 'PolicyHolder', '0-4 days', '61-730 days', 'Older or unavailable', 'Single', 305, 3073970.0),
        ('AllPerils', 'PolicyHolder', '0-4 days', '61-730 days', 'Recent', 'Married', 3, 30890.0),
        ('AllPerils', 'PolicyHolder', '0-4 days', '61-730 days', 'Recent', 'Single', 4, 64530.0),
        ('AllPerils', 'PolicyHolder', '0-4 days', '731+ days', 'Older or unavailable', 'Married', 814, 0.0),
        ('AllPerils', 'PolicyHolder', '0-4 days', '731+ days', 'Older or unavailable', 'Other or unavailable', 5, 0.0),
        ('AllPerils', 'PolicyHolder', '0-4 days', '731+ days', 'Older or unavailable', 'Single', 316, 0.0),
        ('AllPerils', 'PolicyHolder', '0-4 days', '731+ days', 'Recent', 'Married', 3, 0.0),
        ('AllPerils', 'PolicyHolder', '5+ days', '0-60 days', 'Older or unavailable', 'Married', 14, 67660.0),
        ('AllPerils', 'PolicyHolder', '5+ days', '0-60 days', 'Older or unavailable', 'Single', 22, 579490.0),
        ('AllPerils', 'PolicyHolder', '5+ days', '61-730 days', 'Older or unavailable', 'Married', 185, 1420880.0),
        ('AllPerils', 'PolicyHolder', '5+ days', '61-730 days', 'Older or unavailable', 'Other or unavailable', 2, 9970.0),
        ('AllPerils', 'PolicyHolder', '5+ days', '61-730 days', 'Older or unavailable', 'Single', 188, 3416050.0),
        ('AllPerils', 'PolicyHolder', '5+ days', '61-730 days', 'Recent', 'Married', 5, 99400.0),
        ('AllPerils', 'PolicyHolder', '5+ days', '61-730 days', 'Recent', 'Single', 2, 102200.0),
        ('AllPerils', 'PolicyHolder', '5+ days', '731+ days', 'Older or unavailable', 'Married', 235, 0.0),
        ('AllPerils', 'PolicyHolder', '5+ days', '731+ days', 'Older or unavailable', 'Other or unavailable', 3, 0.0),
        ('AllPerils', 'PolicyHolder', '5+ days', '731+ days', 'Older or unavailable', 'Single', 76, 0.0),
        ('AllPerils', 'PolicyHolder', '5+ days', '731+ days', 'Recent', 'Married', 1, 0.0),
        ('AllPerils', 'PolicyHolder', 'Unknown', '0-60 days', 'Older or unavailable', 'Married', 3, 13800.0),
        ('AllPerils', 'PolicyHolder', 'Unknown', '61-730 days', 'Older or unavailable', 'Married', 2, 0.0),
        ('AllPerils', 'PolicyHolder', 'Unknown', '61-730 days', 'Older or unavailable', 'Single', 3, 20520.0),
        ('AllPerils', 'PolicyHolder', 'Unknown', '731+ days', 'Older or unavailable', 'Married', 4, 0.0),
        ('AllPerils', 'ThirdParty', '0-4 days', '0-60 days', 'Older or unavailable', 'Married', 16, 0.0),
        ('AllPerils', 'ThirdParty', '0-4 days', '0-60 days', 'Older or unavailable', 'Other or unavailable', 1, 0.0),
        ('AllPerils', 'ThirdParty', '0-4 days', '0-60 days', 'Older or unavailable', 'Single', 16, 16540.0),
        ('AllPerils', 'ThirdParty', '0-4 days', '0-60 days', 'Recent', 'Married', 1, 0.0),
        ('AllPerils', 'ThirdParty', '0-4 days', '61-730 days', 'Older or unavailable', 'Married', 360, 11680.0),
        ('AllPerils', 'ThirdParty', '0-4 days', '61-730 days', 'Older or unavailable', 'Other or unavailable', 4, 0.0),
        ('AllPerils', 'ThirdParty', '0-4 days', '61-730 days', 'Older or unavailable', 'Single', 125, 53140.0),
        ('AllPerils', 'ThirdParty', '0-4 days', '61-730 days', 'Recent', 'Married', 1, 0.0),
        ('AllPerils', 'ThirdParty', '0-4 days', '61-730 days', 'Recent', 'Single', 2, 40560.0),
        ('AllPerils', 'ThirdParty', '0-4 days', '731+ days', 'Older or unavailable', 'Married', 572, 0.0),
        ('AllPerils', 'ThirdParty', '0-4 days', '731+ days', 'Older or unavailable', 'Other or unavailable', 4, 0.0),
        ('AllPerils', 'ThirdParty', '0-4 days', '731+ days', 'Older or unavailable', 'Single', 217, 0.0),
        ('AllPerils', 'ThirdParty', '0-4 days', '731+ days', 'Recent', 'Married', 2, 0.0),
        ('AllPerils', 'ThirdParty', '5+ days', '0-60 days', 'Older or unavailable', 'Married', 2, 0.0),
        ('AllPerils', 'ThirdParty', '5+ days', '0-60 days', 'Older or unavailable', 'Single', 1, 0.0),
        ('AllPerils', 'ThirdParty', '5+ days', '61-730 days', 'Older or unavailable', 'Married', 98, 42590.0),
        ('AllPerils', 'ThirdParty', '5+ days', '61-730 days', 'Older or unavailable', 'Other or unavailable', 1, 0.0),
        ('AllPerils', 'ThirdParty', '5+ days', '61-730 days', 'Older or unavailable', 'Single', 20, 135980.0),
        ('AllPerils', 'ThirdParty', '5+ days', '731+ days', 'Older or unavailable', 'Married', 135, 0.0),
        ('AllPerils', 'ThirdParty', '5+ days', '731+ days', 'Older or unavailable', 'Other or unavailable', 1, 0.0),
        ('AllPerils', 'ThirdParty', '5+ days', '731+ days', 'Older or unavailable', 'Single', 64, 0.0),
        ('AllPerils', 'ThirdParty', 'Unknown', '0-60 days', 'Older or unavailable', 'Married', 3, 0.0),
        ('AllPerils', 'ThirdParty', 'Unknown', '61-730 days', 'Older or unavailable', 'Married', 3, 0.0),
        ('AllPerils', 'ThirdParty', 'Unknown', '61-730 days', 'Recent', 'Single', 1, 15030.0),
        ('AllPerils', 'ThirdParty', 'Unknown', '731+ days', 'Older or unavailable', 'Married', 1, 0.0),
        ('AllPerils', 'ThirdParty', 'Unknown', '731+ days', 'Older or unavailable', 'Single', 1, 0.0),
        ('Collision', 'PolicyHolder', '0-4 days', '0-60 days', 'Older or unavailable', 'Married', 48, 123330.0),
        ('Collision', 'PolicyHolder', '0-4 days', '0-60 days', 'Older or unavailable', 'Other or unavailable', 1, 0.0),
        ('Collision', 'PolicyHolder', '0-4 days', '0-60 days', 'Older or unavailable', 'Single', 26, 292190.0),
        ('Collision', 'PolicyHolder', '0-4 days', '61-730 days', 'Older or unavailable', 'Married', 770, 1163760.0),
        ('Collision', 'PolicyHolder', '0-4 days', '61-730 days', 'Older or unavailable', 'Other or unavailable', 11, 0.0),
        ('Collision', 'PolicyHolder', '0-4 days', '61-730 days', 'Older or unavailable', 'Single', 474, 3119060.0),
        ('Collision', 'PolicyHolder', '0-4 days', '61-730 days', 'Recent', 'Married', 2, 9020.0),
        ('Collision', 'PolicyHolder', '0-4 days', '61-730 days', 'Recent', 'Single', 2, 36430.0),
        ('Collision', 'PolicyHolder', '0-4 days', '731+ days', 'Older or unavailable', 'Married', 1255, 0.0),
        ('Collision', 'PolicyHolder', '0-4 days', '731+ days', 'Older or unavailable', 'Other or unavailable', 17, 0.0),
        ('Collision', 'PolicyHolder', '0-4 days', '731+ days', 'Older or unavailable', 'Single', 585, 0.0),
        ('Collision', 'PolicyHolder', '0-4 days', '731+ days', 'Recent', 'Married', 5, 0.0),
        ('Collision', 'PolicyHolder', '0-4 days', '731+ days', 'Recent', 'Other or unavailable', 1, 0.0),
        ('Collision', 'PolicyHolder', '0-4 days', '731+ days', 'Recent', 'Single', 2, 0.0),
        ('Collision', 'PolicyHolder', '5+ days', '0-60 days', 'Older or unavailable', 'Married', 12, 70930.0),
        ('Collision', 'PolicyHolder', '5+ days', '0-60 days', 'Older or unavailable', 'Other or unavailable', 1, 0.0),
        ('Collision', 'PolicyHolder', '5+ days', '0-60 days', 'Older or unavailable', 'Single', 11, 237300.0),
        ('Collision', 'PolicyHolder', '5+ days', '0-60 days', 'Recent', 'Single', 1, 7350.0),
        ('Collision', 'PolicyHolder', '5+ days', '61-730 days', 'Older or unavailable', 'Married', 255, 1116140.0),
        ('Collision', 'PolicyHolder', '5+ days', '61-730 days', 'Older or unavailable', 'Other or unavailable', 3, 11370.0),
        ('Collision', 'PolicyHolder', '5+ days', '61-730 days', 'Older or unavailable', 'Single', 194, 2992830.0),
        ('Collision', 'PolicyHolder', '5+ days', '61-730 days', 'Recent', 'Married', 2, 18980.0),
        ('Collision', 'PolicyHolder', '5+ days', '61-730 days', 'Recent', 'Single', 1, 31500.0),
        ('Collision', 'PolicyHolder', '5+ days', '731+ days', 'Older or unavailable', 'Married', 305, 0.0),
        ('Collision', 'PolicyHolder', '5+ days', '731+ days', 'Older or unavailable', 'Other or unavailable', 4, 0.0),
        ('Collision', 'PolicyHolder', '5+ days', '731+ days', 'Older or unavailable', 'Single', 145, 0.0),
        ('Collision', 'PolicyHolder', 'Unknown', '0-60 days', 'Older or unavailable', 'Married', 2, 7840.0),
        ('Collision', 'PolicyHolder', 'Unknown', '0-60 days', 'Older or unavailable', 'Single', 2, 14190.0),
        ('Collision', 'PolicyHolder', 'Unknown', '61-730 days', 'Older or unavailable', 'Married', 2, 35580.0),
        ('Collision', 'PolicyHolder', 'Unknown', '61-730 days', 'Older or unavailable', 'Single', 5, 7520.0),
        ('Collision', 'PolicyHolder', 'Unknown', '61-730 days', 'Recent', 'Single', 1, 19700.0),
        ('Collision', 'PolicyHolder', 'Unknown', '731+ days', 'Older or unavailable', 'Married', 5, 0.0),
        ('Collision', 'PolicyHolder', 'Unknown', '731+ days', 'Older or unavailable', 'Other or unavailable', 1, 0.0),
        ('Collision', 'ThirdParty', '0-4 days', '0-60 days', 'Older or unavailable', 'Married', 20, 0.0),
        ('Collision', 'ThirdParty', '0-4 days', '0-60 days', 'Older or unavailable', 'Single', 10, 44720.0),
        ('Collision', 'ThirdParty', '0-4 days', '0-60 days', 'Recent', 'Single', 1, 50200.0),
        ('Collision', 'ThirdParty', '0-4 days', '61-730 days', 'Older or unavailable', 'Married', 359, 19460.0),
        ('Collision', 'ThirdParty', '0-4 days', '61-730 days', 'Older or unavailable', 'Other or unavailable', 7, 0.0),
        ('Collision', 'ThirdParty', '0-4 days', '61-730 days', 'Older or unavailable', 'Single', 190, 260360.0),
        ('Collision', 'ThirdParty', '0-4 days', '61-730 days', 'Recent', 'Married', 1, 0.0),
        ('Collision', 'ThirdParty', '0-4 days', '731+ days', 'Older or unavailable', 'Married', 586, 0.0),
        ('Collision', 'ThirdParty', '0-4 days', '731+ days', 'Older or unavailable', 'Other or unavailable', 4, 0.0),
        ('Collision', 'ThirdParty', '0-4 days', '731+ days', 'Older or unavailable', 'Single', 286, 0.0),
        ('Collision', 'ThirdParty', '0-4 days', '731+ days', 'Recent', 'Married', 1, 0.0),
        ('Collision', 'ThirdParty', '0-4 days', '731+ days', 'Recent', 'Single', 1, 0.0),
        ('Collision', 'ThirdParty', '5+ days', '0-60 days', 'Older or unavailable', 'Married', 2, 0.0),
        ('Collision', 'ThirdParty', '5+ days', '0-60 days', 'Older or unavailable', 'Single', 5, 0.0),
        ('Collision', 'ThirdParty', '5+ days', '61-730 days', 'Older or unavailable', 'Married', 79, 21340.0),
        ('Collision', 'ThirdParty', '5+ days', '61-730 days', 'Older or unavailable', 'Other or unavailable', 2, 0.0),
        ('Collision', 'ThirdParty', '5+ days', '61-730 days', 'Older or unavailable', 'Single', 47, 119860.0),
        ('Collision', 'ThirdParty', '5+ days', '731+ days', 'Older or unavailable', 'Married', 131, 0.0),
        ('Collision', 'ThirdParty', '5+ days', '731+ days', 'Older or unavailable', 'Single', 68, 0.0),
        ('Collision', 'ThirdParty', 'Unknown', '0-60 days', 'Older or unavailable', 'Married', 5, 0.0),
        ('Collision', 'ThirdParty', 'Unknown', '0-60 days', 'Older or unavailable', 'Single', 1, 0.0),
        ('Collision', 'ThirdParty', 'Unknown', '61-730 days', 'Older or unavailable', 'Married', 2, 0.0),
        ('Collision', 'ThirdParty', 'Unknown', '61-730 days', 'Older or unavailable', 'Single', 1, 0.0),
        ('Collision', 'ThirdParty', 'Unknown', '731+ days', 'Older or unavailable', 'Married', 1, 0.0),
        ('Collision', 'ThirdParty', 'Unknown', '731+ days', 'Older or unavailable', 'Single', 1, 0.0),
        ('Liability', 'PolicyHolder', '0-4 days', '0-60 days', 'Older or unavailable', 'Married', 45, 0.0),
        ('Liability', 'PolicyHolder', '0-4 days', '0-60 days', 'Older or unavailable', 'Single', 17, 0.0),
        ('Liability', 'PolicyHolder', '0-4 days', '0-60 days', 'Recent', 'Married', 1, 0.0),
        ('Liability', 'PolicyHolder', '0-4 days', '61-730 days', 'Older or unavailable', 'Married', 910, 44700.0),
        ('Liability', 'PolicyHolder', '0-4 days', '61-730 days', 'Older or unavailable', 'Other or unavailable', 8, 0.0),
        ('Liability', 'PolicyHolder', '0-4 days', '61-730 days', 'Older or unavailable', 'Single', 435, 377340.0),
        ('Liability', 'PolicyHolder', '0-4 days', '61-730 days', 'Recent', 'Married', 3, 0.0),
        ('Liability', 'PolicyHolder', '0-4 days', '61-730 days', 'Recent', 'Single', 3, 32440.0),
        ('Liability', 'PolicyHolder', '0-4 days', '731+ days', 'Older or unavailable', 'Married', 1302, 0.0),
        ('Liability', 'PolicyHolder', '0-4 days', '731+ days', 'Older or unavailable', 'Other or unavailable', 12, 0.0),
        ('Liability', 'PolicyHolder', '0-4 days', '731+ days', 'Older or unavailable', 'Single', 676, 0.0),
        ('Liability', 'PolicyHolder', '0-4 days', '731+ days', 'Recent', 'Married', 3, 0.0),
        ('Liability', 'PolicyHolder', '0-4 days', '731+ days', 'Recent', 'Single', 1, 0.0),
        ('Liability', 'PolicyHolder', '5+ days', '0-60 days', 'Older or unavailable', 'Married', 6, 0.0),
        ('Liability', 'PolicyHolder', '5+ days', '0-60 days', 'Older or unavailable', 'Single', 7, 56540.0),
        ('Liability', 'PolicyHolder', '5+ days', '61-730 days', 'Older or unavailable', 'Married', 211, 56290.0),
        ('Liability', 'PolicyHolder', '5+ days', '61-730 days', 'Older or unavailable', 'Other or unavailable', 4, 0.0),
        ('Liability', 'PolicyHolder', '5+ days', '61-730 days', 'Older or unavailable', 'Single', 121, 182130.0),
        ('Liability', 'PolicyHolder', '5+ days', '61-730 days', 'Recent', 'Married', 1, 0.0),
        ('Liability', 'PolicyHolder', '5+ days', '731+ days', 'Older or unavailable', 'Married', 339, 0.0),
        ('Liability', 'PolicyHolder', '5+ days', '731+ days', 'Older or unavailable', 'Other or unavailable', 3, 0.0),
        ('Liability', 'PolicyHolder', '5+ days', '731+ days', 'Older or unavailable', 'Single', 168, 0.0),
        ('Liability', 'PolicyHolder', '5+ days', '731+ days', 'Recent', 'Married', 2, 0.0),
        ('Liability', 'PolicyHolder', '5+ days', '731+ days', 'Recent', 'Single', 1, 0.0),
        ('Liability', 'PolicyHolder', 'Unknown', '0-60 days', 'Older or unavailable', 'Married', 2, 0.0),
        ('Liability', 'PolicyHolder', 'Unknown', '731+ days', 'Older or unavailable', 'Single', 1, 0.0),
        ('Liability', 'ThirdParty', '0-4 days', '0-60 days', 'Older or unavailable', 'Married', 8, 0.0),
        ('Liability', 'ThirdParty', '0-4 days', '0-60 days', 'Older or unavailable', 'Single', 3, 21620.0),
        ('Liability', 'ThirdParty', '0-4 days', '61-730 days', 'Older or unavailable', 'Married', 158, 0.0),
        ('Liability', 'ThirdParty', '0-4 days', '61-730 days', 'Older or unavailable', 'Single', 65, 0.0),
        ('Liability', 'ThirdParty', '0-4 days', '61-730 days', 'Recent', 'Single', 1, 0.0),
        ('Liability', 'ThirdParty', '0-4 days', '731+ days', 'Older or unavailable', 'Married', 240, 0.0),
        ('Liability', 'ThirdParty', '0-4 days', '731+ days', 'Older or unavailable', 'Single', 107, 0.0),
        ('Liability', 'ThirdParty', '5+ days', '0-60 days', 'Older or unavailable', 'Married', 2, 0.0),
        ('Liability', 'ThirdParty', '5+ days', '0-60 days', 'Older or unavailable', 'Single', 1, 0.0),
        ('Liability', 'ThirdParty', '5+ days', '61-730 days', 'Older or unavailable', 'Married', 38, 0.0),
        ('Liability', 'ThirdParty', '5+ days', '61-730 days', 'Older or unavailable', 'Single', 12, 0.0),
        ('Liability', 'ThirdParty', '5+ days', '731+ days', 'Older or unavailable', 'Married', 63, 0.0),
        ('Liability', 'ThirdParty', '5+ days', '731+ days', 'Older or unavailable', 'Single', 27, 0.0),
        ('Liability', 'ThirdParty', 'Unknown', '61-730 days', 'Older or unavailable', 'Married', 1, 0.0),
        ('Liability', 'ThirdParty', 'Unknown', '731+ days', 'Older or unavailable', 'Married', 1, 0.0)
),
detail AS (
    SELECT * FROM historical_groups
    UNION ALL
    SELECT * FROM historical_snapshot
    WHERE NOT EXISTS (SELECT 1 FROM historical_groups)
),
baseline AS (
    SELECT SUM(total_loss) * 1.0 / SUM(n) AS expected_loss
    FROM detail
),
coverage_fault AS (
    SELECT coverage, fault, SUM(n) AS n, SUM(total_loss) AS total_loss
    FROM detail
    GROUP BY coverage, fault
),
reporting AS (
    SELECT coverage, fault, reporting_group, SUM(n) AS n, SUM(total_loss) AS total_loss
    FROM detail
    GROUP BY coverage, fault, reporting_group
),
policy AS (
    SELECT coverage, fault, reporting_group, policy_group,
           SUM(n) AS n, SUM(total_loss) AS total_loss
    FROM detail
    GROUP BY coverage, fault, reporting_group, policy_group
),
candidate_groups AS (
    SELECT c.claim_id, c.claim_month,
           (COALESCE(f.total_loss, 0) + 25.0 * b.expected_loss)
           / (COALESCE(f.n, 0) + 25.0) AS base_score,
           COALESCE(r.total_loss, 0) AS reporting_loss,
           COALESCE(r.n, 0) AS reporting_n,
           COALESCE(p.total_loss, 0) AS policy_loss,
           COALESCE(p.n, 0) AS policy_n,
           COALESCE(d.total_loss, 0) AS detail_loss,
           COALESCE(d.n, 0) AS detail_n
    FROM gp4_claim_features AS c
    CROSS JOIN baseline AS b
    LEFT JOIN coverage_fault AS f USING (coverage, fault)
    LEFT JOIN reporting AS r USING (coverage, fault, reporting_group)
    LEFT JOIN policy AS p USING (coverage, fault, reporting_group, policy_group)
    LEFT JOIN detail AS d USING (
        coverage, fault, reporting_group, policy_group, address_group, marital_group
    )
    WHERE c.filed_date >= '2024-01-01'
      AND c.filed_date <  '2024-04-01'
),
reporting_scores AS (
    SELECT *, (reporting_loss + 25.0 * base_score) / (reporting_n + 25.0) AS reporting_score
    FROM candidate_groups
),
policy_scores AS (
    SELECT *, (policy_loss + 35.0 * reporting_score) / (policy_n + 35.0) AS policy_score
    FROM reporting_scores
),
scores AS (
    SELECT claim_id, claim_month,
           (detail_loss + 50.0 * policy_score) / (detail_n + 50.0) AS expected_loss
    FROM policy_scores
),
ranked AS (
    SELECT claim_id, claim_month, expected_loss,
           ROW_NUMBER() OVER (
               PARTITION BY claim_month ORDER BY expected_loss DESC, claim_id ASC
           ) AS review_rank
    FROM scores
)
SELECT claim_id, review_rank
FROM ranked
WHERE review_rank <= 300
  AND expected_loss > CASE WHEN review_rank <= 200 THEN 100 ELSE 200 END
ORDER BY claim_month, review_rank;
