# Implementation Plan - Devops Improvements Dashboard

- [] 1. Use environment name + DOMAIN_NAME to derive all the URLs

  - All the urls used in the application should be derived from the environment name and a base domain name. Example: If the environment name is "dev01" and the domain name is "example.com", then the URLs should be constructed as "dev01.example.com/keycloak".

  - The domain name should be configurable via an environment variable (e.g., DOMAIN_NAME).

- [] 2. Reusable actions for the pipelines (there are a lot of duplicated code)

  - Identify common tasks in the CI/CD pipelines that are repeated across multiple jobs or stages.

  - Create reusable actions or templates for these common tasks to reduce code duplication and improve maintainability.

  - Update the existing pipelines to utilize these reusable actions/templates.

- [] 3. Create a super-workflow combining all the workflows

  - Design a master workflow that orchestrates the execution of all individual workflows in a sequential or parallel manner as needed.

  - Ensure that the super-workflow handles dependencies and error handling appropriately.

  - Update documentation to reflect the new super-workflow structure.

- [x] 4. Automate realm and settings in keycloak

  - Develop scripts or use existing tools to automate the creation and configuration of riai-sec realm in Keycloak.

  - Create a client named temporal in riai-sec realm, and propagate the client secret through SSM secret.

  - Keycloak pipeline creates SSM parameter: `/${environment}/riai/keycloak/temporal/client_secret`

  - Temporal pipeline automatically reads the client secret from SSM (no manual GitHub secret required).

  - Integrate this automation into the deployment pipeline to ensure that Keycloak is configured correctly during deployments.

- [] 5. Use role approach for accessing aws resources

  - Define IAM roles with the necessary permissions for accessing AWS resources required by the application.

  - Update the application and deployment scripts to assume these roles instead of using long-term credentials.

  - Derive the ARN ROLE repository setting name from the environment ACCOUNT_ID to ensure proper access control. Example: arn:aws:iam::${ACCOUNT_ID}:role/YourRoleName


