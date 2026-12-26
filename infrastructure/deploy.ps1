param([string]$Endpoint = 'http://localhost:4566', [string]$Region = 'us-east-1', [switch]$OnlyConsumer)
$ErrorActionPreference = 'Stop'
$Root = Split-Path -Parent $PSScriptRoot
$Account = '000000000000'; $RoleName = 'floci-lambda-execution-role'; $RoleArn = "arn:aws:iam::${Account}:role/$RoleName"
$ProducerName = 'order-producer'; $ConsumerName = 'order-consumer'; $QueueName = 'orders-queue'; $DlqName = 'orders-dlq'; $TableName = 'Orders'
if (-not $env:AWS_ACCESS_KEY_ID) { $env:AWS_ACCESS_KEY_ID = 'test' }; if (-not $env:AWS_SECRET_ACCESS_KEY) { $env:AWS_SECRET_ACCESS_KEY = 'test' }; $env:AWS_DEFAULT_REGION = $Region
function Aws { param([Parameter(ValueFromRemainingArguments=$true)][string[]]$A) & aws --endpoint-url $Endpoint @A; if ($LASTEXITCODE -ne 0) { throw "AWS CLI failed: $($A -join ' ')" } }
function QueueUrl([string]$Name) { $u = & aws --endpoint-url $Endpoint sqs get-queue-url --queue-name $Name --query QueueUrl --output text 2>$null; if ($LASTEXITCODE -ne 0) { return $null }; return ($u | Out-String).Trim() }
function EnsureQueue([string]$Name, [hashtable]$Attrs = @{}) { $u = QueueUrl $Name; if (-not $u) { $a = @('sqs','create-queue','--queue-name',$Name); if ($Attrs.Count) { $a += @('--attributes',($Attrs | ConvertTo-Json -Compress)) }; $u = Aws @a --query QueueUrl --output text }; return ($u | Out-String).Trim() }
New-Item -ItemType Directory -Force -Path (Join-Path $Root 'build') | Out-Null
if (-not $OnlyConsumer) {
  npm install --prefix (Join-Path $Root 'producer'); if ($LASTEXITCODE -ne 0) { throw 'Producer npm install failed' }
  $dlqUrl = EnsureQueue $DlqName
  $dlqArn = Aws sqs get-queue-attributes --queue-url $dlqUrl --attribute-names QueueArn --query 'Attributes.QueueArn' --output text
  $redrive = @{ deadLetterTargetArn = $dlqArn; maxReceiveCount = '3' } | ConvertTo-Json -Compress
  $queueUrl = EnsureQueue $QueueName @{ VisibilityTimeout = '45'; RedrivePolicy = $redrive }
  Aws dynamodb create-table --table-name $TableName --attribute-definitions AttributeName=orderId,AttributeType=S --key-schema AttributeName=orderId,KeyType=HASH --billing-mode PAY_PER_REQUEST 2>$null | Out-Null
  $trustPath = Join-Path $Root 'build/trust-policy.json'; Set-Content $trustPath '{"Version":"2012-10-17","Statement":[{"Effect":"Allow","Principal":{"Service":"lambda.amazonaws.com"},"Action":"sts:AssumeRole"}]}' -NoNewline
  Aws iam create-role --role-name $RoleName --assume-role-policy-document "file://$trustPath" 2>$null | Out-Null
  $policyPath = Join-Path $Root 'build/lab-policy.json'; Set-Content $policyPath '{"Version":"2012-10-17","Statement":[{"Effect":"Allow","Action":["sqs:SendMessage","sqs:ReceiveMessage","sqs:DeleteMessage","sqs:GetQueueAttributes","dynamodb:PutItem"],"Resource":"*"},{"Effect":"Allow","Action":["logs:CreateLogGroup","logs:CreateLogStream","logs:PutLogEvents"],"Resource":"*"}]}' -NoNewline
  Aws iam put-role-policy --role-name $RoleName --policy-name FlociOrderLabPolicy --policy-document "file://$policyPath" | Out-Null
  Start-Sleep -Seconds 3
  $pdir = Join-Path $Root 'producer'; Compress-Archive -Path (Join-Path $pdir '*') -DestinationPath (Join-Path $Root 'build/producer.zip') -Force
  $penv = @{ Variables = @{ ORDERS_QUEUE_URL = $queueUrl; AWS_ENDPOINT_URL = $Endpoint } } | ConvertTo-Json -Compress
  $p = Join-Path $Root 'build/producer.zip'; $exists = & aws --endpoint-url $Endpoint lambda get-function --function-name $ProducerName 2>$null
  if ($LASTEXITCODE -eq 0) { Aws lambda update-function-code --function-name $ProducerName --zip-file "fileb://$p" | Out-Null; Aws lambda update-function-configuration --function-name $ProducerName --environment $penv --timeout 15 --runtime nodejs22.x | Out-Null } else { Aws lambda create-function --function-name $ProducerName --runtime nodejs22.x --handler index.handler --role $RoleArn --timeout 15 --memory-size 256 --zip-file "fileb://$p" --environment $penv | Out-Null }
  $api = Aws apigateway create-rest-api --name floci-orders-api --query id --output text
  $rootId = Aws apigateway get-resources --rest-api-id $api --query 'items[0].id' --output text
  $res = Aws apigateway create-resource --rest-api-id $api --parent-id $rootId --path-part orders --query id --output text
  Aws apigateway put-method --rest-api-id $api --resource-id $res --http-method POST --authorization-type NONE | Out-Null
  $uri = "arn:aws:apigateway:${Region}:lambda:path/2015-03-31/functions/arn:aws:lambda:${Region}:${Account}:function:${ProducerName}/invocations"
  Aws apigateway put-integration --rest-api-id $api --resource-id $res --http-method POST --type AWS_PROXY --integration-http-method POST --uri $uri | Out-Null
  Aws lambda add-permission --function-name $ProducerName --statement-id "apigateway-orders-$api" --action lambda:InvokeFunction --principal apigateway.amazonaws.com --source-arn "arn:aws:execute-api:${Region}:${Account}:${api}/*/POST/orders" 2>$null | Out-Null
  Aws apigateway create-deployment --rest-api-id $api --stage-name dev | Out-Null
  Write-Host "API URL: https://${api}.execute-api.${Region}.amazonaws.com/dev/orders"
}
npm install --prefix (Join-Path $Root 'consumer'); if ($LASTEXITCODE -ne 0) { throw 'Consumer npm install failed' }
$cdir = Join-Path $Root 'consumer'; Compress-Archive -Path (Join-Path $cdir '*') -DestinationPath (Join-Path $Root 'build/consumer.zip') -Force
$c = Join-Path $Root 'build/consumer.zip'; $cenv = @{ Variables = @{ ORDERS_TABLE = $TableName; AWS_ENDPOINT_URL = $Endpoint } } | ConvertTo-Json -Compress
$exists = & aws --endpoint-url $Endpoint lambda get-function --function-name $ConsumerName 2>$null
if ($LASTEXITCODE -eq 0) { Aws lambda update-function-code --function-name $ConsumerName --zip-file "fileb://$c" | Out-Null; Aws lambda update-function-configuration --function-name $ConsumerName --environment $cenv --timeout 15 --runtime nodejs22.x | Out-Null } else { Aws lambda create-function --function-name $ConsumerName --runtime nodejs22.x --handler index.handler --role $RoleArn --timeout 15 --memory-size 256 --zip-file "fileb://$c" --environment $cenv | Out-Null }
$queueUrl = QueueUrl $QueueName; $queueArn = Aws sqs get-queue-attributes --queue-url $queueUrl --attribute-names QueueArn --query 'Attributes.QueueArn' --output text
$mapping = & aws --endpoint-url $Endpoint lambda list-event-source-mappings --function-name $ConsumerName --event-source-arn $queueArn --query 'EventSourceMappings[0].UUID' --output text 2>$null
if ($LASTEXITCODE -ne 0 -or -not $mapping -or $mapping -eq 'None') { Aws lambda create-event-source-mapping --function-name $ConsumerName --event-source-arn $queueArn --batch-size 1 --enabled | Out-Null }
Write-Host "Deployment complete. Queue: $queueUrl; table: $TableName; DLQ: $DlqName"
Write-Host 'Container networking note: localhost inside a Lambda container may not refer to the Floci host.'
