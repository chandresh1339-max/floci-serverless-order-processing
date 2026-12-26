param([string]$Endpoint = "http://localhost:4566", [string]$QueueName = "orders-queue")
$ErrorActionPreference = "Stop"
$queueUrl = aws --endpoint-url $Endpoint sqs get-queue-url --queue-name $QueueName --query QueueUrl --output text
if ($LASTEXITCODE -ne 0 -or -not $queueUrl) { throw "Could not find queue $QueueName at $Endpoint" }
$message = @{ orderId = "failure-demo-$([guid]::NewGuid().ToString())"; customerId = "customer-failure-test"; items = @(@{ sku = "FAIL-001"; quantity = 1; unitPrice = 1.00 }); createdAt = (Get-Date).ToUniversalTime().ToString("o"); simulateFailure = $true } | ConvertTo-Json -Depth 8 -Compress
aws --endpoint-url $Endpoint sqs send-message --queue-url $queueUrl --message-body $message
if ($LASTEXITCODE -ne 0) { throw "Failed to send test message" }
Write-Host "Failure test message queued. Inspect consumer logs and orders-dlq after retries."
