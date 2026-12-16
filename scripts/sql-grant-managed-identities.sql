-- Run ONCE per environment, connected to the application database as a member of the
-- Entra SQL-admin group (activated through PIM). Terraform cannot do this: creating a
-- database user from an Entra identity is a data-plane operation.
--
-- The names are the user-assigned managed identities created by modules/app_identity.
-- Least privilege: the web app needs read/write on its data, NOT db_owner and NOT DDL.

CREATE USER [id-ubsend-web-prod] FROM EXTERNAL PROVIDER;
ALTER ROLE db_datareader ADD MEMBER [id-ubsend-web-prod];
ALTER ROLE db_datawriter ADD MEMBER [id-ubsend-web-prod];
GRANT EXECUTE TO [id-ubsend-web-prod];          -- stored procedures

CREATE USER [id-ubsend-batch-prod] FROM EXTERNAL PROVIDER;
ALTER ROLE db_datareader ADD MEMBER [id-ubsend-batch-prod];
ALTER ROLE db_datawriter ADD MEMBER [id-ubsend-batch-prod];
GRANT EXECUTE TO [id-ubsend-batch-prod];

-- Schema changes (migrations) run from the pipeline/engineers with a separate, elevated,
-- time-boxed identity - never from the application identity.
