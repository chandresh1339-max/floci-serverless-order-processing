param([string]$Endpoint = "http://localhost:4566")
$ErrorActionPreference = "Stop"
Write-Host "Orders table scan:"
aws --endpoint-url $Endpoint dynamodb scan --table-name Orders
Write-Host "Queue URLs:"
aws --endpoint-url $Endpoint sqs list-queues
$dlqUrl = aws --endpoint-url $Endpoint sqs get-queue-url --queue-name orders-dlq --query QueueUrl --output text 2>$null
if ($LASTEXITCODE -eq 0 -and $dlqUrl) { aws --endpoint-url $Endpoint sqs get-queue-attributes --queue-url $dlqUrl --attribute-names ApproximateNumberOfMessages }
