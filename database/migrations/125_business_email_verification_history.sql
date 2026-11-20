CREATE TABLE IF NOT EXISTS business_email_verification_history (
    challenge_hash VARCHAR(64) PRIMARY KEY,
    email VARCHAR(100) NOT NULL,
    issued_at TIMESTAMP NOT NULL,
    attempted_at TIMESTAMP,
    finished_at TIMESTAMP,
    status VARCHAR(20) NOT NULL DEFAULT 'pending',
    CONSTRAINT ck_business_email_verification_history_status
        CHECK (status IN ('pending', 'uncertain', 'sent', 'failed'))
);
