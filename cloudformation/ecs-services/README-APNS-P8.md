# APNs .p8 key for Chat Notification (VoIP / CallKit)

The chat-notification service can send iOS VoIP pushes (CallKit) using an Apple .p8 key. In ECS the key is provided via **AWS Secrets Manager** (no .p8 file in the image).

## 1. Create the secret in AWS

Put the **raw contents** of your `.p8` file into a secret. The ECS execution role can read secrets whose name starts with `{Environment}-` (e.g. `prod-`).

```bash
# Create secret from your .p8 file (name must start with env, e.g. prod-)
aws secretsmanager create-secret \
  --name "prod-apns-p8-key" \
  --description "APNs .p8 key for Hoop VoIP push" \
  --secret-string file://secrets/Hoop_AuthKey_H2MVQTD5NX.p8
```

To get the **ARN** for the template:

```bash
aws secretsmanager describe-secret --secret-id prod-apns-p8-key --query 'ARN' --output text
```

## 2. Deploy with the secret

Pass the secret ARN when deploying the chat-notification stack:

- **Parameter:** `ApnsP8SecretArn`
- **Value:** the ARN from the step above (e.g. `arn:aws:secretsmanager:us-east-1:123456789012:secret:prod-apns-p8-key-AbCdEf`)

Optional parameters (defaults are in the template):

- `ApnsKeyId` – Key ID from Apple Developer (default: H2MVQTD5NX)
- `ApnsTeamId` – Team ID (default: F7DJ7H4B5V)
- `ApnsProduction` – `true` for production APNs, `false` for sandbox (default: false)

If you leave `ApnsP8SecretArn` empty (default), the task definition will not inject the secret and VoIP push will be skipped (no .p8 key in the container).

## 3. Local development

- Put the `.p8` file under `chat-notification-service/secrets/Hoop_AuthKey_H2MVQTD5NX.p8`, or
- Set `APNS_P8_KEY_PATH` to the path of your .p8 file, or
- Set `APNS_P8_KEY_CONTENT` to the key contents (e.g. for testing).

The app writes `APNS_P8_KEY_CONTENT` to a temp file and uses that path for the APNs provider.
