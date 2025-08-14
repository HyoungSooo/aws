# 🔧 02. Variables - Terraform 변수 시스템 완전 분석

> **파일 역할**: 프로젝트 전체에서 사용하는 변수들의 정의와 검증 규칙 설정

## 🔍 파일 개요

`variables.tf`는 Terraform 프로젝트의 **설정 중앙집중화**를 담당합니다. 다음과 같은 역할을 수행합니다:

- **입력 매개변수 정의** - 외부에서 설정 가능한 값들
- **기본값 제공** - 설정하지 않았을 때의 기본 동작
- **유효성 검증** - 잘못된 값 입력 방지
- **문서화** - 각 변수의 목적과 사용법 설명
- **타입 안전성** - 변수 타입 강제

---

## 📚 라인바이라인 분석

### 🔧 Lines 1-15: Environment 변수
```hcl
# Variables Configuration

variable "environment" {
  description = "Environment name (dev, staging, prod)"
  type        = string
  default     = "dev"
  
  validation {
    condition     = contains(["dev", "staging", "prod"], var.environment)
    error_message = "Environment must be one of: dev, staging, prod."
  }
}
```

#### 🔍 Variable 블록 구조
**필수 요소들**:
- **`description`**: 변수 설명 (문서화)
- **`type`**: 데이터 타입 지정
- **`default`**: 기본값 (선택사항)
- **`validation`**: 유효성 검증 (선택사항)

#### 🔍 Line 4: `type = string`
**Terraform 지원 타입들**:
```hcl
# 기본 타입들
type = string        # "hello"
type = number        # 123, 45.67
type = bool          # true, false

# 컬렉션 타입들
type = list(string)  # ["a", "b", "c"]
type = set(string)   # {"a", "b", "c"} (중복 제거)
type = map(string)   # {key1 = "value1", key2 = "value2"}

# 복합 타입들
type = object({
  name = string
  age  = number
})

# any 타입 (모든 값 허용)
type = any
```

#### 🔍 Lines 8-11: Validation 블록
```hcl
validation {
  condition     = contains(["dev", "staging", "prod"], var.environment)
  error_message = "Environment must be one of: dev, staging, prod."
}
```

**실제 동작**:
```bash
# ✅ 유효한 값
terraform apply -var="environment=prod"

# ❌ 무효한 값
terraform apply -var="environment=test"
Error: Invalid value for variable
Environment must be one of: dev, staging, prod.
```

**`contains()` 함수**:
- 첫 번째 인자: 리스트
- 두 번째 인자: 찾을 값
- 반환: true/false

---

### 🔧 Lines 17-25: Region 변수들
```hcl
variable "primary_region" {
  description = "Primary AWS region"
  type        = string
  default     = "us-east-1"
}

variable "secondary_region" {
  description = "Secondary AWS region for DR"
  type        = string
  default     = "us-west-2"
}
```

#### 🔍 AWS 리전 선택 전략
**Primary Region (us-east-1) 선택 이유**:
```
장점:
- 가장 많은 AWS 서비스 지원
- 새로운 기능 최우선 출시
- 최저 비용 (많은 서비스에서)
- Lambda@Edge 필수 요구사항

단점:
- 높은 경쟁으로 인한 간헐적 성능 이슈
- 장애시 영향 범위 큼
```

**Secondary Region (us-west-2) 선택 이유**:
```
장점:
- us-east-1과 물리적으로 멀리 떨어짐
- 독립적인 전력/네트워크 인프라
- 대부분의 서비스 지원

재해복구 효과:
- 자연재해 영향 최소화
- 네트워크 분할 대응
- 정치적 리스크 분산
```

---

### 🔧 Lines 27-33: Cognito Domain 변수
```hcl
variable "cognito_domain_prefix" {
  description = "Cognito domain prefix"
  type        = string
  default     = "watermark-auth"
}
```

#### 🔍 Cognito Domain 활용
**실제 사용 예시**:
```
설정값: "watermark-auth"
Environment: "dev"
Random suffix: "a1b2c3d4"

최종 도메인: watermark-auth-dev-a1b2c3d4.auth.us-east-1.amazoncognito.com

Hosted UI URL:
https://watermark-auth-dev-a1b2c3d4.auth.us-east-1.amazoncognito.com/login?client_id=abc123&response_type=code&scope=openid&redirect_uri=https://myapp.com/callback
```

---

### 🔧 Lines 35-40: CORS Origins
```hcl
variable "allowed_origins" {
  description = "Allowed CORS origins"
  type        = list(string)
  default     = ["http://localhost:3000", "https://localhost:3000"]
}
```

#### 🔍 CORS 보안 모델
**개발 vs 운영 환경**:
```hcl
# 개발 환경 (기본값)
allowed_origins = [
  "http://localhost:3000",   # React 개발 서버
  "https://localhost:3000"   # HTTPS 개발 서버
]

# 운영 환경
allowed_origins = [
  "https://myapp.com",
  "https://www.myapp.com",
  "https://app.myapp.com"
]
```

**보안 중요성**:
```
❌ 위험한 설정:
allowed_origins = ["*"]  # 모든 도메인 허용

✅ 안전한 설정:
allowed_origins = ["https://trusted-domain.com"]  # 신뢰할 수 있는 도메인만
```

---

### 🔧 Lines 42-60: 성능 및 제한 변수들
```hcl
variable "max_file_size_mb" {
  description = "Maximum file size in MB"
  type        = number
  default     = 50
}

variable "lambda_timeout" {
  description = "Lambda function timeout in seconds"
  type        = number
  default     = 30
}

variable "sqs_visibility_timeout" {
  description = "SQS visibility timeout in seconds"
  type        = number
  default     = 180
}
```

#### 🔍 Performance Tuning 변수들
**`max_file_size_mb = 50`**:
```
API Gateway 제한: 10MB (직접 업로드시)
Lambda 제한: 256MB (메모리 내 처리시)

우리 전략:
- S3 Presigned URL로 직접 업로드 → 제한 없음
- 50MB = 고화질 이미지에 적합한 크기
```

**`lambda_timeout = 30`**:
```
API Gateway 제한: 29초
Lambda 최대: 15분

30초 선택 이유:
- API 응답성 보장
- 사용자 경험 최적화
- 비용 효율성
```

**`sqs_visibility_timeout = 180`**:
```
SQS 메커니즘:
1. 메시지 수신 → 180초간 다른 소비자에게 숨김
2. 처리 완료 → 메시지 삭제
3. 처리 실패 → 180초 후 다시 표시

180초 = 이미지 처리에 충분한 시간
```

---

### 🔧 Lines 62-68: 보안 헤더 변수
```hcl
variable "custom_header_name" {
  description = "Custom header name for API protection"
  type        = string
  default     = "X-Custom-Auth-Header"
  sensitive   = true
}
```

#### 🔍 `sensitive = true` 속성
**민감 정보 보호**:
```bash
# sensitive = false (기본값)
terraform plan
+ custom_header_name = "X-Custom-Auth-Header"  # 화면에 표시

# sensitive = true
terraform plan  
+ custom_header_name = (sensitive value)  # 값 숨김
```

**민감 정보 전파**:
```hcl
# 민감한 변수를 사용하는 리소스도 자동으로 민감해짐
resource "aws_wafv2_web_acl" "main" {
  name = var.custom_header_name  # 이 값도 (sensitive value)로 표시
}
```

---

### 🔧 Lines 70-76: S3 Lifecycle 변수
```hcl
variable "s3_lifecycle_transition_days" {
  description = "Days before transitioning to IA storage"
  type        = number
  default     = 30
}
```

#### 🔍 S3 Storage Class 전략
**비용 최적화 계산**:
```
Standard Storage (처음 30일):
- $0.023/GB/월
- 즉시 접근 가능

Standard-IA (30일 후):
- $0.0125/GB/월 (45% 절약)
- 검색 요금: $0.01/GB

Glacier (90일 후):
- $0.004/GB/월 (83% 절약)
- 검색 시간: 1-5분
```

**30일 선택 이유**:
- 최근 업로드 이미지는 자주 접근
- 30일 이후 접근 빈도 급감
- 비용 절약 효과 최대화

---

### 🔧 Lines 78-89: CloudFront Price Class
```hcl
variable "cloudfront_price_class" {
  description = "CloudFront price class"
  type        = string
  default     = "PriceClass_100"
  
  validation {
    condition = contains([
      "PriceClass_All",
      "PriceClass_200", 
      "PriceClass_100"
    ], var.cloudfront_price_class)
    error_message = "Price class must be PriceClass_All, PriceClass_200, or PriceClass_100."
  }
}
```

#### 🔍 CloudFront 가격 정책
**지역별 커버리지와 비용**:
```
PriceClass_All ($$$):
- 전 세계 모든 엣지 로케이션
- 최고 성능, 최대 비용

PriceClass_200 ($$):
- 북미, 유럽, 아시아, 인도
- 균형잡힌 성능과 비용

PriceClass_100 ($):
- 북미, 유럽만
- 최소 비용, 기본 성능
```

**실제 비용 차이**:
```
월 1TB 전송 기준:
- PriceClass_All: ~$85
- PriceClass_200: ~$68 (20% 절약)
- PriceClass_100: ~$51 (40% 절약)
```

---

### 🔧 Lines 91-105: 모니터링 변수들
```hcl
variable "route53_health_check_path" {
  description = "Health check path for Route53"
  type        = string
  default     = "/health"
}

variable "enable_xray_tracing" {
  description = "Enable X-Ray tracing"
  type        = bool
  default     = true
}

variable "enable_detailed_monitoring" {
  description = "Enable detailed CloudWatch monitoring"
  type        = bool
  default     = true
}
```

#### 🔍 Boolean 변수 활용
**조건부 리소스 생성**:
```hcl
# X-Ray 샘플링 규칙 (조건부 생성)
resource "aws_xray_sampling_rule" "main" {
  count = var.enable_xray_tracing ? 1 : 0  # true면 1개, false면 0개 생성
  
  rule_name = "${local.project_name}-sampling-rule"
  # ... 기타 설정
}
```

**환경별 설정 예시**:
```bash
# 개발 환경 (비용 절약)
terraform apply -var="enable_detailed_monitoring=false"

# 운영 환경 (완전 모니터링)
terraform apply -var="enable_detailed_monitoring=true"
```

---

### 🔧 Lines 140-175: OAuth Provider 변수들
```hcl
# Additional variables for OAuth providers
variable "google_client_id" {
  description = "Google OAuth client ID"
  type        = string
  default     = ""
  sensitive   = true
}

variable "google_client_secret" {
  description = "Google OAuth client secret"
  type        = string
  default     = ""
  sensitive   = true
}

variable "facebook_app_id" {
  description = "Facebook app ID"
  type        = string
  default     = ""
  sensitive   = true
}

variable "facebook_app_secret" {
  description = "Facebook app secret"
  type        = string
  default     = ""
  sensitive   = true
}
```

#### 🔍 OAuth 통합 변수들
**빈 문자열 기본값의 의미**:
```hcl
default = ""  # OAuth 설정 선택사항

# 사용 예시 (cognito.tf에서)
resource "aws_cognito_identity_provider" "google" {
  count = var.google_client_id != "" ? 1 : 0  # 설정된 경우만 생성
  
  provider_details = {
    client_id     = var.google_client_id
    client_secret = var.google_client_secret
  }
}
```

**OAuth 설정 방법**:
```bash
# Google OAuth 설정
terraform apply \
  -var="google_client_id=123456789.apps.googleusercontent.com" \
  -var="google_client_secret=GOCSPX-abcdef123456"

# Facebook OAuth 설정  
terraform apply \
  -var="facebook_app_id=1234567890123456" \
  -var="facebook_app_secret=abcdef1234567890abcdef1234567890"
```

---

## 🤔 설계 결정 분석

### 💡 변수 설계 원칙

#### 1. **기본값의 철학**
```
개발 친화적 기본값:
- environment = "dev"  # 개발 환경 우선
- enable_xray_tracing = true  # 디버깅 용이성
- lambda_timeout = 30  # 안전한 여유시간

운영에서는 명시적 설정 권장:
terraform apply -var="environment=prod"
```

#### 2. **유효성 검증 전략**
```
중요한 enum 값들만 검증:
- environment: 잘못 설정시 전체 인프라 영향
- cloudfront_price_class: 비용에 직접적 영향

자유도가 필요한 값들은 검증 생략:
- domain_name: 다양한 형태 가능
- alert_email: 정규식 검증이 복잡함
```

#### 3. **민감 정보 처리**
```
sensitive = true 적용 대상:
- OAuth 클라이언트 정보
- 커스텀 헤더명 (보안 관련)
- 이메일 주소 (개인정보)

일반 설정은 투명하게:
- 리전명, 환경명 등은 공개 정보
```

---

## ⚡ 실제 사용 시나리오

### 🚀 개발 환경 설정
```bash
# 기본 개발 환경 (모든 기본값 사용)
terraform apply

# 결과:
# - environment: "dev"
# - primary_region: "us-east-1"
# - enable_xray_tracing: true
# - lambda_timeout: 30
```

### 🚀 운영 환경 설정
```bash
# terraform.tfvars 파일 생성
cat > terraform.tfvars << EOF
environment = "prod"
primary_region = "us-east-1"
secondary_region = "us-west-2"
domain_name = "myapp.com"
alert_email = "ops@myapp.com"
cloudfront_price_class = "PriceClass_200"
max_file_size_mb = 100
lambda_timeout = 60
monthly_budget_limit = 500
EOF

terraform apply
```

### 🚀 다중 환경 관리
```bash
# 환경별 tfvars 파일
terraform apply -var-file="environments/dev.tfvars"
terraform apply -var-file="environments/staging.tfvars" 
terraform apply -var-file="environments/prod.tfvars"
```

---

## 🔧 커스터마이징 가이드

### 💼 새로운 변수 추가

#### 1. 간단한 변수
```hcl
variable "backup_retention_days" {
  description = "Number of days to retain backups"
  type        = number
  default     = 7
}
```

#### 2. 복합 객체 변수
```hcl
variable "database_config" {
  description = "Database configuration"
  type = object({
    instance_class    = string
    allocated_storage = number
    multi_az         = bool
  })
  default = {
    instance_class    = "db.t3.micro"
    allocated_storage = 20
    multi_az         = false
  }
}
```

#### 3. 검증이 있는 변수
```hcl
variable "instance_type" {
  description = "EC2 instance type"
  type        = string
  default     = "t3.micro"
  
  validation {
    condition = can(regex("^[a-z][0-9][a-z]?\\.", var.instance_type))
    error_message = "Instance type must be a valid EC2 instance type."
  }
}
```

### 💼 환경별 변수 관리
```bash
# environments/dev.tfvars
environment = "dev"
lambda_timeout = 30
enable_detailed_monitoring = false
monthly_budget_limit = 50

# environments/prod.tfvars
environment = "prod"
lambda_timeout = 60
enable_detailed_monitoring = true
monthly_budget_limit = 1000
cloudfront_price_class = "PriceClass_200"
```

---

## ❗ 주의사항

### ⚠️ 민감 정보 관리
```bash
# ❌ 위험: 커맨드라인에 민감 정보
terraform apply -var="google_client_secret=GOCSPX-secret123"
# 히스토리에 기록됨!

# ✅ 안전: 환경변수 사용
export TF_VAR_google_client_secret="GOCSPX-secret123"
terraform apply

# ✅ 안전: .tfvars 파일 (.gitignore 추가)
echo "terraform.tfvars" >> .gitignore
```

### ⚠️ 타입 안전성
```hcl
# ❌ 타입 불일치
variable "timeout" {
  type = number
}

# 사용시
timeout = "30"  # 문자열을 숫자 변수에 할당 → 에러

# ✅ 올바른 사용
timeout = 30    # 숫자 할당
```

### ⚠️ 기본값 주의사항
```hcl
# ❌ 위험한 기본값
variable "delete_protection" {
  type    = bool
  default = false  # 실수로 리소스 삭제 가능
}

# ✅ 안전한 기본값
variable "delete_protection" {
  type    = bool
  default = true   # 명시적으로 false 설정해야 삭제 가능
}
```

---

## 💡 Pro Tips

### 🎯 변수 구조화
```hcl
# 관련 변수들을 객체로 그룹화
variable "monitoring" {
  description = "Monitoring configuration"
  type = object({
    enable_xray           = bool
    enable_detailed_logs  = bool
    alert_email          = string
    budget_limit         = number
  })
  default = {
    enable_xray          = true
    enable_detailed_logs = true
    alert_email         = ""
    budget_limit        = 100
  }
}
```

### 🎯 동적 기본값
```hcl
# locals에서 복잡한 기본값 계산
locals {
  # 환경별 다른 기본값
  default_timeout = var.environment == "prod" ? 60 : 30
  
  # 조건부 기본값
  monitoring_enabled = var.environment != "dev"
}
```

### 🎯 변수 문서화
```hcl
variable "complex_config" {
  description = <<EOF
복잡한 설정 변수입니다.

사용 예시:
{
  name = "my-config"
  enabled = true
  settings = {
    timeout = 30
    retries = 3
  }
}

주의사항:
- timeout은 5-300 사이 값이어야 함
- retries는 1-10 사이 값 권장
EOF
  
  type = object({
    name     = string
    enabled  = bool
    settings = object({
      timeout = number
      retries = number
    })
  })
}
```

### 🎯 변수 검증 패턴
```hcl
# 이메일 형식 검증
variable "admin_email" {
  type = string
  
  validation {
    condition = can(regex("^[a-zA-Z0-9._%+-]+@[a-zA-Z0-9.-]+\\.[a-zA-Z]{2,}$", var.admin_email))
    error_message = "Admin email must be a valid email address."
  }
}

# 범위 검증
variable "worker_count" {
  type = number
  
  validation {
    condition = var.worker_count >= 1 && var.worker_count <= 100
    error_message = "Worker count must be between 1 and 100."
  }
}

# 조건부 검증
variable "ssl_certificate_arn" {
  type = string
  
  validation {
    condition = var.ssl_certificate_arn == "" || can(regex("^arn:aws:acm:", var.ssl_certificate_arn))
    error_message = "SSL certificate ARN must be empty or a valid ACM certificate ARN."
  }
}
```

---

**다음 파일**: [`03-outputs.md`](./03-outputs.md) - 출력 값과 참조 시스템 완전 분석
