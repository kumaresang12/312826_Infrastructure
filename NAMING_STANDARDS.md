# Environment variables (defined in GitHub): 

AWS_ACCOUNT_NAME
	sandbox, engineering, production (case insensitive)

AWS_REGION
	us-east-1, us-west-2

ENVIRONMENT_TYPE
	production, test, sandbox, development

CLIENT_ID (keep it short, maybe maximum 4 characters)
	riai, boi
	
PRODUCT
	riai

OWNER:
	RI.AI SRE Devops Team
	
MANAGED_BY: (optional, defaults to SRE IAC DevOps)
	Engineering Team


# Tags:
	EnvironmentName: ${environment}
	EnvironmentType: ${ENVIRONMENT_TYPE}
	ClientId: ${CLIENT_ID}
	Project: ${PRODUCT}
	Owner: ${OWNER}
	ManagedBy: ${MANAGED_BY}

# Resource Names:

${environment}-${CLIENT_ID}[-${functional identifier}][-${resource type short code}]

* -${functional identifier} is only needed if you have more than one resource of the same type: no identifier means "common". Keep it short.
** resource type short code is optional but highly recommended, unless there is good reason for not having it (two/three characters, normally matching aws standards)

## Examples:

devops03-riai-marketplace-s3 (bucket)
devops03-riai-canvas (bucket, but is accessible and visible from external tools, so it is justified to skip the resource type short code)
	
devops03-keycloak-tg (target group)	
devops03-temporal-tg (target group)	

devops03-riai-eks (eks)
devops03-riai-marketplace-eks (future additional no common eks for marketplace, if needed)
