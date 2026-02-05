[] ssm urls for keycloak, milvus, etc should not be handled by foundation, but by its own module

[] when running several pipelines in the same branch for the same environment, the yml report commit can fail with not having latest error. add rebase if possible or force... Each pipeline should report only to its own file. And a concurrency handle should be nice

[] 0.0.0.0/0 in the cluster access cidr must be removed, it must be the agent ip only

[] Replace keycloak config scripts with terraform module

[] add support for multiple repos in oidc role

[] eks-ip-whitelisting is failing often when closing with "An error occurred (InvalidParameterException) when calling the UpdateClusterConfig operation: Cluster is already at the desired configuration with endpointPrivateAccess: true , endpointPublicAccess: true, and Public Endpoint Restrictions: [135.119.38.42/32, 0.0.0.0/0, 68.220.57.98/32, 20.81.159.35/32]" Normally it is because somebody changed manually (or other pipeline) at the same time. Ignore if the error is that the config is already set.