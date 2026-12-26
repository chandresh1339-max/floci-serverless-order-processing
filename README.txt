FLOCI SERVERLESS ORDER PROCESSING LAB
=====================================

Architecture:
Client -> API Gateway POST /orders -> Producer Lambda -> SQS orders-queue
-> Consumer Lambda -> DynamoDB Orders
Failed messages move to orders-dlq after 3 receives.

Prerequisites: Floci at http://localhost:4566, AWS CLI v2, Node.js 22, PowerShell.

Use dummy local credentials only in this lab:
$env:AWS_ACCESS_KEY_ID = 'test'
$env:AWS_SECRET_ACCESS_KEY = 'test'
$env:AWS_DEFAULT_REGION = 'us-east-1'
aws --endpoint-url http://localhost:4566 sts get-caller-identity

Install dependencies:
npm install --prefix producer
npm install --prefix consumer

DEPLOYMENT NOTE
The deployment script creates the queue, DLQ, DynamoDB table, Lambda functions,
API Gateway REST API, permissions, and SQS event source mapping. See
infrastructure/deploy.ps1. Review endpoint/network settings for your Floci version.

API TEST
Use the API URL printed by deploy.ps1:
$body = Get-Content ./tests/sample-order.json -Raw
Invoke-RestMethod -Method Post -Uri '<API_URL>' -ContentType 'application/json' -Body $body

FAILURE TEST
Run scripts/invoke-consumer-failure.ps1. It sends a message with
simulateFailure=true. The consumer intentionally throws, SQS retries after
the visibility timeout, and the message is moved to the DLQ after the
configured receive threshold. Inspect with scripts/check-orders.ps1.

IDEMPOTENCY
The consumer uses a DynamoDB conditional PutItem keyed by orderId. If SQS
redelivers an order already persisted, ConditionalCheckFailedException is
treated as successful duplicate delivery. Other errors are rethrown for retry.

RECOVERY
1. Inspect consumer Lambda logs and the failed DLQ message.
2. Correct the consumer code or invalid data.
3. Redeploy the consumer package.
4. Redrive the DLQ message using SQS StartMessageMoveTask if supported by
   your Floci version. Otherwise send its body to the source queue and delete
   the DLQ copy only after SendMessage succeeds.
5. Verify the order in DynamoDB.

TROUBLESHOOTING
- Queue not found: check endpoint, region, and aws sqs list-queues.
- Lambda cannot reach Floci: localhost inside a container is not the Windows
  host. Use a hostname reachable from the Lambda container/network.
- API 500: inspect producer logs, queue URL, API integration, and invoke permission.
- No DynamoDB item: inspect event source mapping, consumer logs, and table name.
- DLQ empty: allow visibility timeout and retries; inspect redrive policy.

INTERVIEW SCENARIOS
1. Consumer crashes: SQS retries after visibility timeout, then routes to DLQ.
2. Consumer writes then times out: message may redeliver; conditional write
   prevents duplicate order creation.
3. Poison message: isolate in DLQ, investigate, fix, and redrive.
4. Scaling: tune concurrency, visibility timeout, batch size, and DynamoDB capacity.
5. Production: add least-privilege IAM, encryption, alarms, tracing, API auth,
   throttling, schema validation, and a tested redrive process.

SECURITY
Never commit real AWS keys, tokens, passwords, or .env files. Floci is a local
emulator; local success does not guarantee production AWS behavior.
