package authz.v1.identity.bearer_token

import rego.v1

jwks_secret := "my-hardcoded-hmac-secret-change-me"

bearer_token := token if {
  value := input.headers["Authorization"]
  startswith(value, "Bearer ")
  token  := substring(value, count("Bearer "), -1)
}

bearer_token := token if {
  not input.headers["Authorization"]
  value := input.headers["authorization"]
  startswith(value, "Bearer ")
  token  := substring(value, count("Bearer "), -1)
}

verified_claims := claims if {
  bearer_token
  [valid, _, claims] := io.jwt.decode_verify(bearer_token, {
    "secret": jwks_secret,
    "alg":    "HS256",
  })
  valid == true
}

default result := {
  "allow":   false,
  "reasons": [{
    "code":    "DEFAULT_DENY",
    "message": "Bearer token verification failed - no rule matched",
    "source":  "bearer_token",
  }],
}

result := {
  "allow":   false,
  "reasons": [{
    "code":    "BEARER_TOKEN_MISSING",
    "message": "Authorization header with Bearer token is required",
    "source":  "bearer_token",
  }],
} if {
  not bearer_token
}

result := {
  "allow":   false,
  "reasons": [{
    "code":    "BEARER_TOKEN_INVALID",
    "message": "Bearer token failed signature / claims verification (exp, iss, aud)",
    "source":  "bearer_token",
  }],
} if {
  bearer_token
  not verified_claims
}

result := {
  "allow":   true,
  "reasons": [],
  "claims":  verified_claims,
} if {
  verified_claims
}
