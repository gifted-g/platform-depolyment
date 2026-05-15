# Chat Notification Service – env vars and secrets

## How envs are set in ECS

- **Environment** (task definition): from CloudFormation parameters; set in template or passed at deploy.
- **Secrets** (task definition): from AWS Secrets Manager (or SSM); injected as env vars at runtime.

## Env vars (from template / parameters)

| Env var | Source | Required | Notes |
|--------|--------|----------|--------|
| NODE_ENV | Template | Yes | `production` |
| PORT | Template | Yes | `3105` |
| REDIS_URL | Template | Yes | From `RedisEndpoint` |
| GROUP_COMMUNITY_SERVICE_URL | Template | Yes | From `LoadBalancerDNS` |
| MONGODB_HOST | Template | Yes | From `DocumentDBEndpoint` |
| MONGODB_PORT | Template | Yes | `27017` |
| MONGODB_DBNAME | Template | Yes | `thriftdb` |
| MONGODB_USERNAME | **Secret** | Yes | From `DocumentDBSecretArn` |
| MONGODB_PASSWORD | **Secret** | Yes | From `DocumentDBSecretArn` |
| JWT_SECRET | **Secret** | Yes (prod) | From `JwtSecretArn` (base64 string) |
| APNS_KEY_ID | Parameter | No | Default in template |
| APNS_TEAM_ID | Parameter | No | Default in template |
| APNS_PRODUCTION | Parameter | No | `false` / `true` |
| APNS_P8_KEY_CONTENT | **Secret** | No (VoIP) | From `ApnsP8SecretArn` when set |
| ONESIGNAL_APP_ID | Parameter | No (push) | Set for push; health shows "unconfigured" if missing |
| ONESIGNAL_API_KEY | Parameter | No (push) | Set for push |
| ALLOWED_ORIGINS | Parameter | No | CORS; default in template |

The app can use either **MONGODB_URI** (single connection string) or **MONGODB_HOST + MONGODB_PORT + MONGODB_DBNAME + MONGODB_USERNAME + MONGODB_PASSWORD** (ECS uses the latter).

## Deploy script env vars (optional)

Set these **before** running the deploy script if you want them passed into the stack:

```bash
export JWT_SECRET_ARN="arn:aws:secretsmanager:region:account:secret:prod-chat-jwt-xxxx"
export ONESIGNAL_APP_ID="your-app-id"
export ONESIGNAL_API_KEY="your-api-key"
export ALLOWED_ORIGINS="https://app.hoop.africa,https://hoop.africa"
./deploy-services-only.sh
```

## Creating the JWT secret (required for auth)

Create a secret whose **value** is your JWT secret (base64), then pass its ARN as `JwtSecretArn`:

```bash
# Create secret (value = base64-encoded secret, same as auth service)
aws secretsmanager create-secret \
  --name "prod-chat-jwt" \
  --description "JWT secret for chat-notification" \
  --secret-string "your-base64-secret-here"
```

Use the same JWT secret value as your auth-user service (same signing key).

## Optional app env vars (not in template)

These are read by the app but **not** in the ECS task definition. Add them as extra Environment entries or use a shared “app config” secret if you need them:

- EMAIL_HOST, EMAIL_PORT, EMAIL_USER, EMAIL_PASSWORD, EMAIL_FROM, EMAIL_FROM_NAME
- WEBHOOK_SECRET, WEBHOOK_RETRY_ATTEMPTS
- GROUP_SERVICE_API_KEY
- APP_NAME, APP_URL
- ENABLE_EMAIL_NOTIFICATIONS, ENABLE_PUSH_NOTIFICATIONS, etc.
- LOG_LEVEL, SERVICE_NAME, SERVICE_VERSION
