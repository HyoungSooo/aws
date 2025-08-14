# 🚀 01. Main.tf - Terraform 프로젝트의 심장

> **파일 역할**: Terraform 프로젝트의 기본 설정과 전체 아키텍처의 기초를 담당

## 🔍 파일 개요

`main.tf`는 Terraform 프로젝트의 **진입점**입니다. 여기서 다음과 같은 핵심 설정들을 정의합니다:

- **Provider 설정** - 어떤 클라우드를 사용할지
- **버전 제약** - 호환되는 Terraform 버전
- **공통 변수** - 프로젝트 전체에서 사용할 값들
- **멀티 리전 설정** - 재해복구를 위한 다중 리전

---

## 📚 라인바이라인 분석

### 🔧 Lines 1-3: 파일 헤더
```hcl
# Image Watermark Serverless Architecture
# Main Terraform Configuration
```

**🎯 목적**: 파일의 역할과 프로젝트 설명
- `#`으로 시작하는 주석
- 코드 실행에는 영향 없음
- 팀원들을 위한 문서화

---

### 🔧 Lines 5-18: Terraform 블록
```hcl
terraform {
  required_version = ">= 1.0"
  required_providers {
    aws = {
      source  = "hashicorp/aws"
      version = "~> 5.0"
    }
    random = {
      source  = "hashicorp/random"
      version = "~> 3.1"
    }
  }
}
```

#### 🔍 Line 5: `terraform {}` 블록
**역할**: Terraform 자체의 설정을 정의

#### 🔍 Line 6: `required_version = ">= 1.0"`
**의미**: 
- Terraform **1.0 이상** 버전에서만 실행 가능
- `>=` = "이상" 연산자
- 하위 호환성 보장을 위한 최소 버전 명시

**실제 동작**:
```bash
# Terraform 0.15 사용 시
$ terraform init
❌ Error: This configuration requires Terraform >= 1.0

# Terraform 1.5 사용 시  
$ terraform init
✅ Success: Version check passed
```

#### 🔍 Lines 7-17: `required_providers` 블록
**역할**: 사용할 Provider들과 버전 명시

**🔍 AWS Provider (Lines 8-11)**:
```hcl
aws = {
  source  = "hashicorp/aws"
  version = "~> 5.0"
}
```

- **`source`**: Provider의 공식 주소
  - `hashicorp/aws` = HashiCorp에서 공식 제공하는 AWS Provider
  - Terraform Registry에서 다운로드
  
- **`version = "~> 5.0"`**: 버전 제약
  - `~>` = "Pessimistic constraint" (호환 가능한 업데이트만)
  - `~> 5.0` = 5.0 이상, 6.0 미만 (5.1, 5.9는 OK, 6.0은 NO)
  - 안정성과 기능 업데이트의 균형

**🔍 Random Provider (Lines 12-16)**:
```hcl
random = {
  source  = "hashicorp/random"
  version = "~> 3.1"
}
```

**🤔 왜 Random Provider가 필요할까?**
- 고유한 리소스 이름 생성 (S3 버킷명 중복 방지)
- 보안 토큰 생성
- 테스트 환경별 구분

---

### 🔧 Lines 20-31: Primary Provider 설정
```hcl
provider "aws" {
  region = var.primary_region
  
  default_tags {
    tags = {
      Project     = "watermark-serverless"
      Environment = var.environment
      ManagedBy   = "terraform"
    }
  }
}
```

#### 🔍 Line 20: `provider "aws"` 블록
**역할**: AWS 연결 설정

#### 🔍 Line 21: `region = var.primary_region`
**동작**:
- `var.primary_region`은 `variables.tf`에서 정의 (기본값: "us-east-1")
- 이 Provider로 생성되는 모든 리소스는 해당 리전에 생성
- **Primary 리전** = 메인 서비스가 동작하는 리전

#### 🔍 Lines 23-30: `default_tags` 블록
**⚡ 실제 동작**:
```
이 Provider로 생성하는 모든 AWS 리소스에 자동으로 태그 추가:
- Project: "watermark-serverless"  
- Environment: "dev" (또는 설정값)
- ManagedBy: "terraform"
```

**💰 비용 관리 효과**:
```
AWS Cost Explorer에서:
"Project=watermark-serverless" 태그로 필터링
→ 이 프로젝트만의 정확한 비용 확인 가능
```

**🔐 보안 효과**:
```
IAM 정책에서:
"ManagedBy=terraform" 태그가 있는 리소스만 삭제 허용
→ 수동 생성 리소스 보호
```

---

### 🔧 Lines 33-48: Secondary Provider 설정
```hcl
provider "aws" {
  alias  = "secondary"
  region = var.secondary_region
  
  default_tags {
    tags = {
      Project     = "watermark-serverless"
      Environment = var.environment
      ManagedBy   = "terraform"
      Region      = "secondary"
    }
  }
}
```

#### 🔍 Line 34: `alias = "secondary"`
**핵심 개념**: **Provider Alias**
- 같은 Provider를 여러 번 정의할 때 사용
- `aws.secondary`로 참조 가능

**🤔 왜 두 개의 AWS Provider가 필요할까?**

**재해복구(DR) 전략**:
```
Primary Region (us-east-1):
- 메인 서비스 운영
- 사용자 트래픽 처리

Secondary Region (us-west-2):  
- 백업 및 복제본
- Primary 장애시 자동 전환
```

**실제 사용 예시**:
```hcl
# Primary 리전에 S3 버킷 생성
resource "aws_s3_bucket" "primary" {
  bucket = "my-bucket-primary"
  # provider 명시 안 함 = 기본 provider 사용
}

# Secondary 리전에 S3 버킷 생성  
resource "aws_s3_bucket" "secondary" {
  provider = aws.secondary  # ← alias 사용
  bucket   = "my-bucket-secondary"
}
```

#### 🔍 Line 43: `Region = "secondary"`
**추가 태그**: Secondary 리전임을 명시
- 비용 분석시 리전별 구분 가능
- 모니터링에서 Primary/Secondary 구분

---

### 🔧 Lines 50-52: Data Sources
```hcl
data "aws_caller_identity" "current" {}
data "aws_region" "current" {}
```

#### 🔍 Data Sources 개념
**Resource vs Data Source**:
- **Resource**: 새로 생성하는 것 (`resource "aws_s3_bucket"`)
- **Data Source**: 기존에 있는 정보 조회 (`data "aws_caller_identity"`)

#### 🔍 `aws_caller_identity`
**조회 정보**:
```hcl
data.aws_caller_identity.current.account_id  # AWS 계정 ID
data.aws_caller_identity.current.arn         # 현재 사용자 ARN  
data.aws_caller_identity.current.user_id     # 사용자 ID
```

**실제 사용 예시**:
```hcl
# IAM 정책에서 자신의 계정 ID 참조
"arn:aws:s3:::my-bucket/${data.aws_caller_identity.current.account_id}/*"
```

#### 🔍 `aws_region`  
**조회 정보**:
```hcl
data.aws_region.current.name         # "us-east-1"
data.aws_region.current.description  # "US East (N. Virginia)"
```

---

### 🔧 Lines 54-56: Random ID 생성
```hcl
resource "random_id" "suffix" {
  byte_length = 4
}
```

#### 🔍 Random ID의 역할
**S3 버킷명 고유성 보장**:
```
S3 버킷명은 전 세계적으로 고유해야 함
"my-bucket" → 이미 사용중일 가능성 높음
"my-bucket-a1b2c3d4" → 거의 확실히 고유함
```

**`byte_length = 4`의 의미**:
- 4바이트 = 32비트 = 8자리 16진수
- 예시: `a1b2c3d4`, `f9e8d7c6`
- 충돌 확률: 1/4,294,967,296 (매우 낮음)

**실제 사용 예시**:
```hcl
bucket_name = "${local.project_name}-${var.environment}-${random_id.suffix.hex}"
# 결과: "watermark-serverless-dev-a1b2c3d4"
```

---

### 🔧 Lines 58-66: Local Values
```hcl
locals {
  project_name = "watermark-serverless"
  bucket_name  = "${local.project_name}-${var.environment}-${random_id.suffix.hex}"
  common_tags = {
    Project     = local.project_name
    Environment = var.environment
  }
}
```

#### 🔍 Locals 블록의 역할
**Variables vs Locals**:
- **Variables**: 외부에서 입력받는 값 (`var.environment`)
- **Locals**: 내부에서 계산/조합하는 값 (`local.bucket_name`)

#### 🔍 계산된 값들
**`bucket_name` 계산 과정**:
```
local.project_name     = "watermark-serverless"
var.environment        = "dev" 
random_id.suffix.hex   = "a1b2c3d4"

최종 결과 = "watermark-serverless-dev-a1b2c3d4"
```

**`common_tags` 재사용**:
```hcl
# 여러 리소스에서 동일한 태그 적용
resource "aws_s3_bucket" "example" {
  tags = local.common_tags  # ← 중복 제거
}

resource "aws_lambda_function" "example" {
  tags = local.common_tags  # ← 일관성 보장
}
```

---

## 🤔 설계 결정 분석

### 💡 왜 이렇게 구성했을까?

#### 1. **멀티 리전 설계**
```
단일 리전 Risk:
- 리전 전체 장애시 서비스 중단
- 데이터 손실 위험

멀티 리전 Benefits:
- 99.99% 이상 가용성
- 자동 백업 및 복제
- 글로벌 사용자 대응
```

#### 2. **태그 표준화**
```
무질서한 태그:
- 비용 추적 불가능
- 리소스 관리 혼란

표준화된 태그:
- 자동 비용 할당
- 정책 기반 관리
- 감사 추적 가능
```

#### 3. **버전 제약**
```
버전 제약 없음:
- 예상치 못한 breaking change
- 팀원간 환경 차이

엄격한 버전 관리:
- 안정적인 배포
- 재현 가능한 환경
```

---

## ⚡ 실제 동작 시나리오

### 🚀 `terraform init` 실행시
```bash
$ terraform init

Initializing the backend...
Initializing provider plugins...
- Finding hashicorp/aws versions matching "~> 5.0"...
- Finding hashicorp/random versions matching "~> 3.1"...
- Installing hashicorp/aws v5.31.0...
- Installing hashicorp/random v3.6.0...

Terraform has been successfully initialized!
```

### 🚀 실제 AWS 리소스 생성시
```bash
$ terraform apply

random_id.suffix: Creating...
random_id.suffix: Creation complete after 0s [id=oQRT7Q]

# random_id.suffix.hex = "a10453ed"
# local.bucket_name = "watermark-serverless-dev-a10453ed"
```

---

## 🔧 커스터마이징 가이드

### 💼 환경별 설정
```hcl
# 개발 환경
terraform apply -var="environment=dev"

# 운영 환경  
terraform apply -var="environment=prod"
```

### 🌍 리전 변경
```hcl
# variables.tf에서 수정
variable "primary_region" {
  default = "ap-northeast-2"  # 서울 리전
}

variable "secondary_region" {
  default = "ap-southeast-1"  # 싱가포르 리전
}
```

### 🏷️ 추가 태그
```hcl
locals {
  common_tags = {
    Project     = local.project_name
    Environment = var.environment
    Owner       = "devops-team"      # 추가
    CostCenter  = "engineering"      # 추가
    Backup      = "required"         # 추가
  }
}
```

---

## ❗ 주의사항

### ⚠️ Provider 버전 호환성
```hcl
# 잘못된 설정
version = ">= 5.0"  # 6.0에서 breaking change 가능

# 올바른 설정
version = "~> 5.0"  # 5.x 내에서만 업데이트
```

### ⚠️ 리전별 서비스 가용성
```
모든 AWS 서비스가 모든 리전에서 제공되지 않음:
- 선택한 리전에서 필요한 서비스 지원 확인 필요
- 특히 신규 서비스들은 주요 리전부터 출시
```

### ⚠️ Random ID 불변성
```hcl
# Random ID 재생성을 원할 때
resource "random_id" "suffix" {
  byte_length = 4
  
  keepers = {
    version = "2"  # 이 값을 변경하면 ID 재생성
  }
}
```

---

## 💡 Pro Tips

### 🎯 효율적인 개발 워크플로우
```bash
# 1. 빠른 문법 검사
terraform validate

# 2. 변경사항 미리보기
terraform plan

# 3. 특정 리소스만 적용
terraform apply -target=random_id.suffix
```

### 🎯 디버깅 기법
```bash
# Terraform 로그 활성화
export TF_LOG=DEBUG
terraform apply

# 특정 provider 로그만
export TF_LOG_PROVIDER=DEBUG
```

### 🎯 상태 관리
```bash
# 현재 상태 확인
terraform show

# 특정 리소스 상태 확인  
terraform state show random_id.suffix
```

---

**다음 파일**: [`02-variables.md`](./02-variables.md) - 변수 시스템의 완전 분석
