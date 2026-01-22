# Environment Settings (defined in github): 

environment_type
	production, test, sandbox, development

environment_name (keep it short, maybe maximum 8 characters)
	devops03, devops11
	
client_id (keep it short, maybe maximum 4 characters)
	riai, bankofireland
	
product
	riai

owner:
	RI.AI SRE Devops Team
	
managedBy: (optional, defaults to SRE IAC DevOps)
	Engineering Team

# Tags:
	EnvironmentName: ${environment_name}
	EnvironmentType: ${environment_type}
	ClientId: ${client_id}
    Project: ${project}
    Owner: ${owner}
	ManagedBy: ${managedBy}

# Resource Names:

${environment_name}-${client_id}[-${functional identifier}][-${resource type short code}]

* -${functional identifier} is only needed if you have more than resource of the same type: no identifier means "common". Keep it short.
** resource type short code is optional but highly recommended, aunless there is good reason for not having it (two/three characters, normally matching aws standards)

## Examples:

devops03-riai-marketplace-s3 (bucket)
deops03-riai-canvas (bucket, but is accessible and visible from external tools, so it is justified to skip the resource type short code)
	
devops3-keycloak-tg (target group)	
devops03-temporal-tg (target group)	

devops03-riai-eks (eks)
devops03-riai-marketplace-eks (future additional no common eks for marketplace, if needed)
