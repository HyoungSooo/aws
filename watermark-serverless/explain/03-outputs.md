# 📤 03. Outputs - Terraform 출력 시스템 완전 분석

> **파일 역할**: 생성된 리소스의 중요한 정보를 외부에 노출하고 다른 모듈에서 참조 가능하게 만들기

## 🔍 파일 개요

`outputs.tf`는 Terraform의 **정보 공유 허브**입니다. 다음과 같은 핵심 역할을 수행합니다:

- **리소스 정보 노출** - 생성된 AWS 리소스의 중요 속성값들
- **모듈 간 연결** - 다른 Terraform 모듈에서 참조 가능
- **스크립트 연동** - CI/CD 파이프라인에서 동적으로 값 활용
- **문서화** - 프로젝트의 핵심 엔드포인트와 식별자 제공
- **상태 공유** - 팀원들과 인프라 정보 공유

---

## 📚 라인바이라인 분석

### 🔧 Lines 1-20: API Gateway 출력값들
```hcl
# Output Values

output "api_gateway_url" {
  description = "API Gateway invoke URL"
  value       = aws_api_gateway_deployment.main.invoke_url
}

output "api_gateway_stage_url" {
  description = "API Gateway stage URL"
  value       = "${aws_api_gateway_deployment.main.invoke_url}${aws_api_gateway_stage.main.stage_name}"
}

output "api_gateway_id" {
  description = "API Gateway REST API ID"
  value       = aws_api_gateway_rest_api.main.id
}

output "api_gateway_execution_arn" {
  description = "API Gateway execution ARN"
  value       = aws_api_gateway_rest_api.main.execution_arn
}
```

#### 🔍 Output 블록 구조
**기본 구성 요소**:
```hcl
output "output_name" {
  description = "human readable description"  # 문서화
  value       = resource.type.name.attribute  # 실제 값
  sensitive   = true/false                    # 민감 정보 여부 (선택)
  depends_on  = [resource.type.name]          # 명시적 종속성 (선택)
}
```

#### 🔍 API Gateway URL 구성
**Base URL vs Stage URL**:
```bash
# api_gateway_url (기본 URL)
https://abc123def4.execute-api.us-east-1.amazonaws.com/

# api_gateway_stage_url (스테이지 포함)
https://abc123def4.execute-api.us-east-1.amazonaws.com/prod

# 실제 엔드포인트 호출 예시
curl https://abc123def4.execute-api.us-east-1.amazonaws.com/prod/upload
curl https://abc123def4.execute-api.us-east-1.amazonaws.com/prod/watermark
```

#### 🔍 ARN vs ID 차이점
**REST API ID**:
```
값: abc123def4
용도: 
- API Gateway 설정 수정
- Lambda 권한 설정
- CloudWatch 로그 그룹 식별
```

**Execution ARN**:
```
값: arn:aws:execute-api:us-east-1:123456789012:abc123def4/*/*
용도:
- Lambda 함수 권한 정책
- IAM 정책에서 리소스 지정
- CloudTrail 이벤트 필터링
```

---

### 🔧 Lines 22-35: CloudFront 배포 정보
```hcl
output "cloudfront_distribution_id" {
  description = "CloudFront distribution ID"
  value       = aws_cloudfront_distribution.main.id
}

output "cloudfront_domain_name" {
  description = "CloudFront distribution domain name"
  value       = aws_cloudfront_distribution.main.domain_name
}

output "cloudfront_hosted_zone_id" {
  description = "CloudFront distribution hosted zone ID"
  value       = aws_cloudfront_distribution.main.hosted_zone_id
}
```

#### 🔍 CloudFront 식별자들의 활용
**Distribution ID**:
```bash
# 캐시 무효화 (invalidation)
aws cloudfront create-invalidation \
  --distribution-id E1234567890ABC \
  --paths "/*"

# 배포 상태 확인
aws cloudfront get-distribution \
  --id E1234567890ABC
```

**Domain Name**:
```
값: d1234567890abc.cloudfront.net
용도:
- 사용자 접근 URL
- DNS CNAME 설정 대상
- 브라우저 캐시 설정
```

**Hosted Zone ID**:
```
값: Z2FDTNDATAQYW2 (CloudFront 고정값)
용도:
- Route53 Alias 레코드 생성시 필수
- 커스텀 도메인 연결
```

---

### 🔧 Lines 37-55: S3 버킷 정보들
```hcl
output "s3_bucket_name" {
  description = "S3 bucket name for file storage"
  value       = aws_s3_bucket.main.bucket
}

output "s3_bucket_regional_domain_name" {
  description = "S3 bucket regional domain name"
  value       = aws_s3_bucket.main.bucket_regional_domain_name
}

output "s3_bucket_arn" {
  description = "S3 bucket ARN"
  value       = aws_s3_bucket.main.arn
}

output "s3_backup_bucket_name" {
  description = "S3 backup bucket name"
  value       = aws_s3_bucket.backup.bucket
}
```

#### 🔍 S3 도메인 이름 이해
**Global vs Regional Domain**:
```bash
# Global Domain (지역 정보 없음)
bucket-name.s3.amazonaws.com
# 특징: 리다이렉트 발생 가능, 레거시 형태

# Regional Domain (권장)
bucket-name.s3.us-east-1.amazonaws.com
# 특징: 직접 연결, 더 빠른 응답, CORS 친화적
```

**실제 사용 예시**:
```javascript
// 프론트엔드에서 presigned URL 사용
const uploadUrl = `https://${s3_bucket_regional_domain_name}/upload-path`;

// CloudFront Origin 설정에서 사용
origin_domain_name = aws_s3_bucket.main.bucket_regional_domain_name
```

---

### 🔧 Lines 57-75: Cognito 인증 정보
```hcl
output "cognito_user_pool_id" {
  description = "Cognito User Pool ID"
  value       = aws_cognito_user_pool.main.id
}

output "cognito_user_pool_client_id" {
  description = "Cognito User Pool Client ID"
  value       = aws_cognito_user_pool_client.main.id
}

output "cognito_domain" {
  description = "Cognito domain URL"
  value       = aws_cognito_user_pool_domain.main.domain
}

output "cognito_identity_pool_id" {
  description = "Cognito Identity Pool ID"
  value       = aws_cognito_identity_pool.main.id
}
```

#### 🔍 Cognito 식별자들의 역할
**User Pool vs Identity Pool**:
```
User Pool ID: us-east-1_AbCdEfGhI
역할: 사용자 인증 (로그인/회원가입)
사용: 
- 프론트엔드 로그인 페이지
- JWT 토큰 검증

Identity Pool ID: us-east-1:12345678-1234-1234-1234-123456789012
역할: AWS 리소스 접근 권한
사용:
- S3 직접 업로드
- API Gateway 호출
```

**클라이언트 설정 예시**:
```javascript
// AWS Amplify 설정
const awsconfig = {
  Auth: {
    region: 'us-east-1',
    userPoolId: cognito_user_pool_id,        // from output
    userPoolWebClientId: cognito_user_pool_client_id,  // from output
    identityPoolId: cognito_identity_pool_id, // from output
  }
};
```

#### 🔍 Cognito Domain 활용
```
Full Domain: watermark-auth-dev-a1b2c3d4.auth.us-east-1.amazoncognito.com

Hosted UI URLs:
- Login: https://{domain}/login?client_id={client_id}&response_type=code&scope=openid&redirect_uri={redirect_uri}
- Logout: https://{domain}/logout?client_id={client_id}&logout_uri={logout_uri}
- Signup: https://{domain}/signup?client_id={client_id}&response_type=code&scope=openid&redirect_uri={redirect_uri}
```

---

### 🔧 Lines 77-95: Lambda 함수 정보
```hcl
output "lambda_upload_function_arn" {
  description = "Upload Lambda function ARN"
  value       = aws_lambda_function.upload.arn
}

output "lambda_watermark_function_arn" {
  description = "Watermark Lambda function ARN"  
  value       = aws_lambda_function.watermark.arn
}

output "lambda_process_function_arn" {
  description = "Process Lambda function ARN"
  value       = aws_lambda_function.process.arn
}

output "lambda_edge_auth_function_arn" {
  description = "Lambda@Edge auth function ARN"
  value       = aws_lambda_function.edge_auth.qualified_arn
}
```

#### 🔍 Lambda ARN vs Qualified ARN
**일반 ARN**:
```
arn:aws:lambda:us-east-1:123456789012:function:watermark-dev-upload
특징: 
- 항상 $LATEST 버전 가리킴
- 일반적인 이벤트 소스에서 사용
```

**Qualified ARN** (Lambda@Edge용):
```
arn:aws:lambda:us-east-1:123456789012:function:watermark-dev-edge-auth:1
특징:
- 특정 버전 번호 포함
- Lambda@Edge는 versioned function만 지원
- 불변성 보장
```

**사용 예시**:
```hcl
# CloudFront에서 Lambda@Edge 연결
resource "aws_cloudfront_distribution" "main" {
  default_cache_behavior {
    lambda_function_association {
      event_type   = "viewer-request"
      lambda_arn   = aws_lambda_function.edge_auth.qualified_arn  # qualified_arn 필수!
      include_body = false
    }
  }
}
```

---

### 🔧 Lines 97-110: SQS 대기열 정보
```hcl
output "sqs_watermark_queue_url" {
  description = "SQS watermark queue URL"
  value       = aws_sqs_queue.watermark.url
}

output "sqs_watermark_queue_arn" {
  description = "SQS watermark queue ARN"
  value       = aws_sqs_queue.watermark.arn
}

output "sqs_dlq_url" {
  description = "SQS DLQ URL"
  value       = aws_sqs_queue.dlq.url
}
```

#### 🔍 SQS URL vs ARN 활용
**Queue URL 사용**:
```python
import boto3

sqs = boto3.client('sqs')

# 메시지 전송
sqs.send_message(
    QueueUrl=queue_url,  # Output에서 가져온 URL
    MessageBody=json.dumps({
        'bucket': 'my-bucket',
        'key': 'image.jpg'
    })
)

# 메시지 수신
messages = sqs.receive_message(
    QueueUrl=queue_url,
    MaxNumberOfMessages=10
)
```

**Queue ARN 사용**:
```hcl
# Lambda 이벤트 소스 매핑
resource "aws_lambda_event_source_mapping" "sqs_trigger" {
  event_source_arn = aws_sqs_queue.watermark.arn  # ARN 사용
  function_name    = aws_lambda_function.process.arn
  batch_size       = 10
}
```

---

### 🔧 Lines 112-125: Route53 헬스체크 정보
```hcl
output "route53_health_check_id" {
  description = "Route53 health check ID"
  value       = aws_route53_health_check.main.id
}

output "route53_primary_record_name" {
  description = "Route53 primary record name"
  value       = aws_route53_record.primary.name
}

output "route53_failover_record_name" {
  description = "Route53 failover record name"  
  value       = aws_route53_record.failover.name
}
```

#### 🔍 Route53 Failover 메커니즘
**헬스체크 동작**:
```
Primary Health Check:
1. 30초마다 /health 엔드포인트 확인
2. 연속 3회 실패시 FAILURE 상태
3. Route53이 자동으로 failover 레코드로 트래픽 전환

Monitoring:
- CloudWatch 메트릭으로 상태 추적
- SNS 알림으로 장애 즉시 통보
```

**DNS 레코드 구조**:
```
Primary Record:
- Name: api.myapp.com
- Type: A (Alias)
- Value: CloudFront Distribution
- Health Check: Enabled
- Set ID: primary

Failover Record:
- Name: api.myapp.com  # 동일한 이름
- Type: A (Alias)
- Value: Backup CloudFront Distribution
- Health Check: N/A
- Set ID: secondary
```

---

### 🔧 Lines 127-140: WAF 정보
```hcl
output "waf_web_acl_id" {
  description = "WAF Web ACL ID"
  value       = aws_wafv2_web_acl.main.id
}

output "waf_web_acl_arn" {
  description = "WAF Web ACL ARN"
  value       = aws_wafv2_web_acl.main.arn
}

output "waf_ip_set_id" {
  description = "WAF IP set ID"
  value       = aws_wafv2_ip_set.allowed_ips.id
}
```

#### 🔍 WAF 리소스 활용
**Web ACL 연결**:
```hcl
# CloudFront에 WAF 연결
resource "aws_cloudfront_distribution" "main" {
  web_acl_id = aws_wafv2_web_acl.main.arn  # ARN 사용
  # ... 기타 설정
}

# API Gateway에 WAF 연결  
resource "aws_wafv2_web_acl_association" "api" {
  resource_arn = aws_api_gateway_stage.main.arn
  web_acl_arn  = aws_wafv2_web_acl.main.arn
}
```

**IP Set 관리**:
```bash
# AWS CLI로 IP 주소 추가
aws wafv2 update-ip-set \
  --scope CLOUDFRONT \
  --id ${waf_ip_set_id} \
  --addresses "203.0.113.0/24" "198.51.100.0/24"
```

---

### 🔧 Lines 142-160: 모니터링 정보
```hcl
output "cloudwatch_log_group_api" {
  description = "API Gateway CloudWatch log group name"
  value       = aws_cloudwatch_log_group.api_gateway.name
}

output "cloudwatch_log_group_lambda" {
  description = "Lambda CloudWatch log group name"
  value       = aws_cloudwatch_log_group.lambda.name
}

output "sns_topic_arn" {
  description = "SNS topic ARN for alerts"
  value       = aws_sns_topic.alerts.arn
}

output "budget_name" {
  description = "AWS Budget name"
  value       = aws_budgets_budget.monthly.budget_name
}
```

#### 🔍 로그 그룹 활용
**CloudWatch Logs Insights 쿼리**:
```sql
-- API Gateway 에러 로그 분석
fields @timestamp, @message
| filter @message like /ERROR/
| stats count() by bin(5m)

-- Lambda 실행 시간 분석
fields @timestamp, @duration
| filter @type = "REPORT"
| stats avg(@duration), max(@duration), min(@duration) by bin(5m)
```

**프로그래밍 방식 로그 접근**:
```python
import boto3

logs_client = boto3.client('logs')

# 최근 1시간 로그 조회
response = logs_client.filter_log_events(
    logGroupName=log_group_name,  # Output에서 가져온 값
    startTime=int((datetime.now() - timedelta(hours=1)).timestamp() * 1000)
)
```

---

### 🔧 Lines 162-175: 보안 정보 (Sensitive)
```hcl
output "secrets_manager_arn" {
  description = "Secrets Manager ARN"
  value       = aws_secretsmanager_secret.oauth_secrets.arn
  sensitive   = true
}

output "kms_key_id" {
  description = "KMS key ID for encryption"
  value       = aws_kms_key.main.key_id
  sensitive   = true
}

output "custom_header_value" {
  description = "Custom header value for API protection"
  value       = random_password.header_value.result
  sensitive   = true
}
```

#### 🔍 `sensitive = true` 출력값
**보안 출력값의 특별한 동작**:
```bash
# 일반 출력값
terraform output api_gateway_url
https://abc123def4.execute-api.us-east-1.amazonaws.com/

# 민감한 출력값
terraform output custom_header_value
# 오류: 민감한 출력값은 직접 표시할 수 없음

# 민감한 값 확인 방법
terraform output -raw custom_header_value
super-secret-header-value-abc123

# JSON 형태로 모든 출력값 확인 (민감한 값 제외)
terraform output -json
```

**프로그래밍 방식 접근**:
```bash
# CI/CD 파이프라인에서 사용
SECRET_ARN=$(terraform output -raw secrets_manager_arn)
aws secretsmanager get-secret-value --secret-id $SECRET_ARN
```

---

## 🤔 설계 결정 분석

### 💡 출력값 선택 기준

#### 1. **외부 참조가 필요한 값들**
```
✅ 포함해야 할 값들:
- API 엔드포인트 URL (프론트엔드에서 사용)
- Cognito 설정값 (클라이언트 앱 설정)
- S3 버킷명 (백업 스크립트에서 사용)
- CloudFront 도메인 (DNS 설정)

❌ 굳이 노출할 필요 없는 값들:
- IAM 역할 ARN (내부에서만 사용)
- 보안 그룹 ID (동일 프로젝트 내에서만 참조)
- 내부 Lambda 환경변수
```

#### 2. **운영 도구 연동을 위한 값들**
```
모니터링 도구:
- CloudWatch 로그 그룹명
- SNS 토픽 ARN

배포 도구:
- CloudFront Distribution ID (캐시 무효화)
- Lambda 함수 ARN (Blue/Green 배포)

백업 도구:
- S3 버킷명들
- KMS 키 ID
```

#### 3. **보안 등급별 분류**
```
Public (일반 노출):
- API Gateway URL
- CloudFront 도메인
- S3 버킷명

Internal (팀 내부):
- Lambda ARN들
- SQS 큐 URL들
- Route53 레코드명

Sensitive (제한적 접근):
- Secrets Manager ARN
- KMS 키 정보
- 인증 관련 비밀값
```

---

## ⚡ 실제 사용 시나리오

### 🚀 프론트엔드 설정 자동화
```bash
#!/bin/bash
# 프론트엔드 환경변수 파일 생성

cat > .env.production << EOF
REACT_APP_API_URL=$(terraform output -raw api_gateway_stage_url)
REACT_APP_COGNITO_USER_POOL_ID=$(terraform output -raw cognito_user_pool_id)
REACT_APP_COGNITO_CLIENT_ID=$(terraform output -raw cognito_user_pool_client_id)
REACT_APP_COGNITO_IDENTITY_POOL_ID=$(terraform output -raw cognito_identity_pool_id)
REACT_APP_S3_BUCKET=$(terraform output -raw s3_bucket_name)
REACT_APP_CLOUDFRONT_URL=https://$(terraform output -raw cloudfront_domain_name)
EOF
```

### 🚀 CI/CD 파이프라인 연동
```yaml
# GitHub Actions workflow
- name: Deploy Lambda Functions
  run: |
    # Lambda 함수 업데이트
    aws lambda update-function-code \
      --function-name $(terraform output -raw lambda_upload_function_arn | cut -d: -f7) \
      --zip-file fileb://upload-function.zip
    
    # CloudFront 캐시 무효화
    aws cloudfront create-invalidation \
      --distribution-id $(terraform output -raw cloudfront_distribution_id) \
      --paths "/*"
```

### 🚀 모니터링 스크립트
```python
import boto3
import json

# Terraform 출력값 로드
with open('terraform-outputs.json', 'r') as f:
    outputs = json.load(f)

# CloudWatch 메트릭 수집
cloudwatch = boto3.client('cloudwatch')

# API Gateway 메트릭
api_metrics = cloudwatch.get_metric_statistics(
    Namespace='AWS/ApiGateway',
    MetricName='Count',
    Dimensions=[
        {
            'Name': 'ApiName',
            'Value': outputs['api_gateway_id']['value']
        }
    ],
    StartTime=datetime.now() - timedelta(hours=1),
    EndTime=datetime.now(),
    Period=300,
    Statistics=['Sum']
)

# Lambda 메트릭
lambda_metrics = cloudwatch.get_metric_statistics(
    Namespace='AWS/Lambda',
    MetricName='Duration',
    Dimensions=[
        {
            'Name': 'FunctionName',
            'Value': outputs['lambda_upload_function_arn']['value'].split(':')[-1]
        }
    ],
    StartTime=datetime.now() - timedelta(hours=1),
    EndTime=datetime.now(),
    Period=300,
    Statistics=['Average']
)
```

### 🚀 재해복구 스크립트
```bash
#!/bin/bash
# 재해복구 상황에서 수동 페일오버

# 주 지역 상태 확인
PRIMARY_HEALTH=$(aws route53 get-health-check \
  --health-check-id $(terraform output -raw route53_health_check_id) \
  --query 'StatusList[0].Status' --output text)

if [ "$PRIMARY_HEALTH" != "Success" ]; then
  echo "Primary region is down. Initiating failover..."
  
  # Route53 레코드 가중치 조정으로 수동 페일오버
  aws route53 change-resource-record-sets \
    --hosted-zone-id $HOSTED_ZONE_ID \
    --change-batch file://failover-changeset.json
  
  # Slack 알림
  curl -X POST -H 'Content-type: application/json' \
    --data '{"text":"🚨 Failover activated for '$(terraform output -raw route53_primary_record_name)'"}' \
    $SLACK_WEBHOOK_URL
fi
```

---

## 🔧 고급 사용 패턴

### 💼 다중 환경 출력값 관리
```bash
# 환경별 출력값 저장
terraform output -json > outputs/dev-outputs.json
terraform output -json > outputs/staging-outputs.json  
terraform output -json > outputs/prod-outputs.json

# 환경 비교 스크립트
jq -r '.api_gateway_url.value' outputs/dev-outputs.json
jq -r '.api_gateway_url.value' outputs/prod-outputs.json
```

### 💼 출력값 기반 다른 Terraform 프로젝트 참조
```hcl
# 다른 프로젝트에서 이 프로젝트의 출력값 참조
data "terraform_remote_state" "watermark" {
  backend = "s3"
  config = {
    bucket = "my-terraform-state"
    key    = "watermark-serverless/terraform.tfstate"
    region = "us-east-1"
  }
}

# 참조 사용
resource "aws_lambda_function" "additional" {
  # 기존 프로젝트의 VPC 설정 재사용
  vpc_config {
    subnet_ids         = data.terraform_remote_state.watermark.outputs.subnet_ids
    security_group_ids = data.terraform_remote_state.watermark.outputs.security_group_ids
  }
  
  # 기존 프로젝트의 KMS 키 재사용
  kms_key_arn = data.terraform_remote_state.watermark.outputs.kms_key_arn
}
```

### 💼 동적 출력값 생성
```hcl
# 조건부 출력값
output "backup_bucket_name" {
  description = "Backup bucket name (only in prod)"
  value       = var.environment == "prod" ? aws_s3_bucket.backup[0].bucket : null
}

# 계산된 출력값
output "full_api_endpoints" {
  description = "All API endpoints with full URLs"
  value = {
    upload    = "${aws_api_gateway_deployment.main.invoke_url}${aws_api_gateway_stage.main.stage_name}/upload"
    watermark = "${aws_api_gateway_deployment.main.invoke_url}${aws_api_gateway_stage.main.stage_name}/watermark"
    status    = "${aws_api_gateway_deployment.main.invoke_url}${aws_api_gateway_stage.main.stage_name}/status"
  }
}

# 리스트 형태 출력값
output "all_lambda_arns" {
  description = "All Lambda function ARNs"
  value = [
    aws_lambda_function.upload.arn,
    aws_lambda_function.watermark.arn,
    aws_lambda_function.process.arn,
    aws_lambda_function.edge_auth.arn
  ]
}
```

---

## ❗ 주의사항

### ⚠️ 민감한 정보 노출 방지
```hcl
# ❌ 위험: 민감한 정보를 일반 출력값으로
output "database_password" {
  value = aws_db_instance.main.password  # 평문으로 state에 저장됨!
}

# ✅ 안전: sensitive 플래그 사용
output "database_password" {
  value     = aws_db_instance.main.password
  sensitive = true  # 출력시 숨겨짐
}

# ✅ 더 안전: 출력값 자체를 제공하지 않음
# Secrets Manager에 저장하고 ARN만 제공
output "database_secret_arn" {
  value = aws_secretsmanager_secret.db_password.arn
}
```

### ⚠️ 순환 참조 방지
```hcl
# ❌ 잘못된 예: 순환 참조 발생 가능
output "lambda_url" {
  value = "https://${aws_api_gateway_rest_api.main.id}.execute-api.${var.region}.amazonaws.com"
}

resource "aws_lambda_permission" "api_gateway" {
  source_arn = "${aws_api_gateway_rest_api.main.execution_arn}/*"
  # 이 리소스가 output에서 참조하는 리소스에 의존함
}

# ✅ 올바른 예: 명확한 의존성
output "lambda_url" {
  value      = aws_api_gateway_deployment.main.invoke_url
  depends_on = [aws_lambda_permission.api_gateway]  # 명시적 의존성
}
```

### ⚠️ null 값 처리
```hcl
# ❌ null 값으로 인한 오류 발생 가능
output "optional_resource_id" {
  value = aws_instance.optional.id  # 리소스가 없으면 오류
}

# ✅ 조건부 출력값으로 안전하게 처리
output "optional_resource_id" {
  value = var.create_optional_resource ? aws_instance.optional[0].id : null
}

# ✅ try 함수로 오류 방지
output "safe_resource_id" {
  value = try(aws_instance.optional.id, "not-created")
}
```

---

## 💡 Pro Tips

### 🎯 출력값 문서화 모범 사례
```hcl
output "api_endpoint_info" {
  description = <<EOF
API Gateway 엔드포인트 정보

사용법:
- 프론트엔드: REACT_APP_API_URL 환경변수로 설정
- 테스트: curl ${value}/health
- 모니터링: CloudWatch Logs에서 확인

주의사항:
- CORS 설정으로 인해 브라우저에서만 접근 가능
- API 키가 필요한 엔드포인트는 헤더에 x-api-key 추가 필요
EOF
  
  value = aws_api_gateway_deployment.main.invoke_url
}
```

### 🎯 출력값 그룹화
```hcl
# 관련된 출력값들을 객체로 그룹화
output "frontend_config" {
  description = "Frontend application configuration"
  value = {
    api = {
      base_url = aws_api_gateway_deployment.main.invoke_url
      stage    = aws_api_gateway_stage.main.stage_name
    }
    auth = {
      user_pool_id        = aws_cognito_user_pool.main.id
      client_id          = aws_cognito_user_pool_client.main.id
      identity_pool_id   = aws_cognito_identity_pool.main.id
      domain            = aws_cognito_user_pool_domain.main.domain
    }
    storage = {
      bucket_name = aws_s3_bucket.main.bucket
      region     = var.primary_region
    }
    cdn = {
      domain_name = aws_cloudfront_distribution.main.domain_name
    }
  }
}
```

### 🎯 출력값 검증
```hcl
# 출력값에 대한 로컬 검증
output "api_gateway_url" {
  description = "API Gateway invoke URL"
  value       = aws_api_gateway_deployment.main.invoke_url
  
  # 출력값 검증 (로컬에서만 동작)
  precondition {
    condition     = can(regex("^https://", aws_api_gateway_deployment.main.invoke_url))
    error_message = "API Gateway URL must start with https://"
  }
}
```

### 🎯 태그 기반 출력값
```hcl
# 태그를 활용한 동적 출력값 생성
locals {
  # 특정 태그를 가진 리소스들 필터링
  tagged_lambdas = {
    for k, v in {
      upload    = aws_lambda_function.upload
      watermark = aws_lambda_function.watermark
      process   = aws_lambda_function.process
    } : k => v.arn if lookup(v.tags, "public_api", "false") == "true"
  }
}

output "public_lambda_functions" {
  description = "Lambda functions marked as public API"
  value       = local.tagged_lambdas
}
```

---

**다음 파일**: [`04-s3.md`](./04-s3.md) - S3 스토리지와 백업 전략 완전 분석
