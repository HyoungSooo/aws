# 🔐 10. Secrets Manager - 보안 정보 관리와 시크릿 스토어 완전 분석

> **파일 역할**: OAuth 클라이언트 시크릿, API 키, 데이터베이스 암호 등 민감한 정보의 안전한 저장과 관리

## 🔍 파일 개요

`secrets.tf`는 프로젝트의 **보안 금고**입니다. 다음과 같은 핵심 기능을 제공합니다:

- **OAuth Secrets** - Google, Facebook 클라이언트 시크릿 보관
- **API Keys** - 외부 서비스 API 키 관리
- **Database Credentials** - 데이터베이스 접근 정보 보안
- **Automatic Rotation** - 정기적 시크릿 회전
- **Access Control** - 세밀한 접근 권한 제어

---

## 📚 라인바이라인 분석

### 🔧 Lines 1-30: OAuth Secrets Storage
```hcl
# Secrets Manager configuration

# OAuth provider secrets
resource "aws_secretsmanager_secret" "oauth_secrets" {
  name                    = "${local.project_name}-oauth-secrets"
  description            = "OAuth provider client secrets"
  recovery_window_in_days = var.environment == "prod" ? 30 : 0

  replica {
    region = var.secondary_region
  }

  tags = merge(local.common_tags, {
    Purpose = "OAuth authentication"
    Type    = "Credentials"
  })
}

resource "aws_secretsmanager_secret_version" "oauth_secrets" {
  secret_id = aws_secretsmanager_secret.oauth_secrets.id
  secret_string = jsonencode({
    google_client_secret = var.google_client_secret
    facebook_app_secret  = var.facebook_app_secret
    # Additional OAuth providers can be added here
    github_client_secret = ""
    linkedin_client_secret = ""
  })

  # Only create if at least one OAuth secret is provided
  count = (var.google_client_secret != "" || var.facebook_app_secret != "") ? 1 : 0
}
```

#### 🔍 Secrets Manager vs 환경변수
**왜 Secrets Manager를 사용하는가?**
```
환경변수의 문제점:
- Lambda 콘솔에서 평문으로 표시
- Terraform state에 평문 저장
- 코드 변경 없이 수정 불가
- 감사 추적 제한적

Secrets Manager 장점:
- 저장시 자동 암호화
- 접근 시점에만 복호화
- 코드 배포 없이 값 변경 가능
- 상세한 접근 로그
- 자동 회전 지원
```

**실제 사용 시나리오**:
```python
# ❌ 환경변수 사용 (보안 위험)
GOOGLE_CLIENT_SECRET = os.environ['GOOGLE_CLIENT_SECRET']

# ✅ Secrets Manager 사용 (보안 강화)
import boto3

def get_oauth_secrets():
    secrets_client = boto3.client('secretsmanager')
    
    response = secrets_client.get_secret_value(
        SecretId='watermark-dev-oauth-secrets'
    )
    
    secrets = json.loads(response['SecretString'])
    return secrets

# Lambda 함수에서 사용
def handler(event, context):
    secrets = get_oauth_secrets()
    google_secret = secrets['google_client_secret']
    # OAuth 인증 처리...
```

#### 🔍 환경별 복구 정책
**`recovery_window_in_days`**:
```
개발 환경 (0일):
- 즉시 삭제 허용
- 빠른 테스트 사이클
- 데이터 손실 허용

운영 환경 (30일):
- 실수 삭제 방지
- 30일간 복구 가능
- 비즈니스 연속성 보장

실제 동작:
dev 환경: terraform destroy → 즉시 삭제
prod 환경: terraform destroy → 30일 후 삭제
```

#### 🔍 Multi-Region Replication
**`replica` 블록**:
```
보조 지역 복제 이유:
- 재해복구 대응
- 지역간 지연시간 감소
- 고가용성 확보

동기화 메커니즘:
- Primary → Secondary 자동 복제
- 거의 실시간 동기화
- 양방향 복제 아님 (단방향)

사용 예시:
primary_region = "us-east-1"
secondary_region = "us-west-2"

# us-east-1 장애시 us-west-2에서 즉시 접근 가능
```

---

### 🔧 Lines 32-55: Secret Version Management
```hcl
resource "aws_secretsmanager_secret_version" "oauth_secrets" {
  secret_id = aws_secretsmanager_secret.oauth_secrets.id
  secret_string = jsonencode({
    google_client_secret = var.google_client_secret
    facebook_app_secret  = var.facebook_app_secret
    github_client_secret = ""
    linkedin_client_secret = ""
  })

  count = (var.google_client_secret != "" || var.facebook_app_secret != "") ? 1 : 0
}
```

#### 🔍 JSON 형태 시크릿 저장
**구조화된 시크릿 관리**:
```json
{
  "google_client_secret": "GOCSPX-abcdef123456789",
  "facebook_app_secret": "1234567890abcdef1234567890abcdef",
  "github_client_secret": "",
  "linkedin_client_secret": ""
}
```

**장점**:
```
단일 시크릿에 여러 값:
- API 호출 횟수 감소
- 관련 시크릿 그룹화
- 일관된 접근 패턴

빈 문자열 처리:
- 미사용 OAuth 제공자도 구조 유지
- 나중에 쉽게 추가 가능
- 애플리케이션 코드 단순화
```

#### 🔍 조건부 시크릿 생성
**`count` 조건**:
```hcl
count = (var.google_client_secret != "" || var.facebook_app_secret != "") ? 1 : 0
```

**동작 시나리오**:
```
OAuth 설정 없음:
- google_client_secret = ""
- facebook_app_secret = ""
- count = 0 → 시크릿 생성 안함

OAuth 설정 있음:
- google_client_secret = "GOCSPX-xxx"
- facebook_app_secret = ""
- count = 1 → 시크릿 생성함

비용 효율성:
- 불필요한 리소스 생성 방지
- 환경별 다른 설정 허용
```

---

### 🔧 Lines 57-85: Database Secrets (Optional)
```hcl
# Database credentials (if RDS is used)
resource "aws_secretsmanager_secret" "database" {
  count                   = var.enable_database ? 1 : 0
  name                    = "${local.project_name}-database-credentials"
  description            = "Database connection credentials"
  recovery_window_in_days = var.environment == "prod" ? 30 : 0

  replica {
    region = var.secondary_region
  }

  tags = merge(local.common_tags, {
    Purpose = "Database connection"
    Type    = "Credentials"
  })
}

resource "aws_secretsmanager_secret_version" "database" {
  count     = var.enable_database ? 1 : 0
  secret_id = aws_secretsmanager_secret.database[0].id
  
  secret_string = jsonencode({
    username = "admin"
    password = random_password.db_password[0].result
    host     = aws_rds_cluster.main[0].endpoint
    port     = 5432
    dbname   = "watermark"
    engine   = "postgresql"
  })
}
```

#### 🔍 데이터베이스 시크릿 패턴
**완전한 연결 정보**:
```json
{
  "username": "admin",
  "password": "SuperSecureRandomPassword123!",
  "host": "watermark-cluster.cluster-abc123.us-east-1.rds.amazonaws.com",
  "port": 5432,
  "dbname": "watermark",
  "engine": "postgresql"
}
```

**사용 예시**:
```python
import boto3
import psycopg2

def get_db_connection():
    secrets_client = boto3.client('secretsmanager')
    
    response = secrets_client.get_secret_value(
        SecretId='watermark-dev-database-credentials'
    )
    
    db_creds = json.loads(response['SecretString'])
    
    connection = psycopg2.connect(
        host=db_creds['host'],
        port=db_creds['port'],
        database=db_creds['dbname'],
        user=db_creds['username'],
        password=db_creds['password']
    )
    
    return connection

# Lambda에서 사용
def handler(event, context):
    conn = get_db_connection()
    cursor = conn.cursor()
    
    cursor.execute("SELECT * FROM images WHERE user_id = %s", (user_id,))
    results = cursor.fetchall()
    
    conn.close()
    return results
```

---

### 🔧 Lines 87-110: Random Password Generation
```hcl
# Random password for database
resource "random_password" "db_password" {
  count   = var.enable_database ? 1 : 0
  length  = 32
  special = true
  
  # Exclude characters that might cause issues
  override_special = "!#$%&*()-_=+[]{}<>:?"
}

# Custom header value for API protection
resource "random_password" "header_value" {
  length  = 32
  special = false  # Only alphanumeric for header values
  upper   = true
  lower   = true
  numeric = true
}
```

#### 🔍 보안 강도별 암호 생성
**데이터베이스 암호 (최고 보안)**:
```
length = 32: 매우 긴 길이
special = true: 특수문자 포함
override_special = "!#$%&*()-_=+[]{}<>:?": 안전한 특수문자만

제외된 특수문자와 이유:
- " (쌍따옴표): JSON 파싱 문제
- ' (홑따옴표): SQL 인젝션 위험
- \ (백슬래시): 이스케이프 문제
- ` (백틱): 명령어 인젝션 위험
- ; (세미콜론): SQL 구문 종료

보안 강도:
- 32자 + 4종류 문자 = 약 2^190 조합
- 브루트포스 공격 사실상 불가능
```

**커스텀 헤더 값 (중간 보안)**:
```
length = 32: 충분한 길이
special = false: 특수문자 제외
upper, lower, numeric = true: 대소문자 + 숫자

헤더값 특성:
- HTTP 헤더에 사용
- URL 인코딩 불필요
- 파싱 오류 방지
- 웹서버 호환성 확보

사용 예시:
X-Custom-Auth-Header: Abc123Def456Ghi789Jkl012Mno345Pqr
```

---

### 🔧 Lines 112-140: Secret Access Policy
```hcl
# IAM policy for Lambda to access secrets
resource "aws_iam_policy" "secrets_access" {
  name        = "${local.project_name}-secrets-access"
  description = "Allow Lambda functions to access secrets"

  policy = jsonencode({
    Version = "2012-10-17"
    Statement = [
      {
        Effect = "Allow"
        Action = [
          "secretsmanager:GetSecretValue"
        ]
        Resource = [
          aws_secretsmanager_secret.oauth_secrets.arn,
          var.enable_database ? aws_secretsmanager_secret.database[0].arn : null
        ]
      },
      {
        Effect = "Allow"
        Action = [
          "kms:Decrypt"
        ]
        Resource = aws_kms_key.main.arn
        Condition = {
          StringEquals = {
            "kms:ViaService" = "secretsmanager.${var.primary_region}.amazonaws.com"
          }
        }
      }
    ]
  })
}
```

#### 🔍 최소 권한 원칙 적용
**`GetSecretValue`만 허용**:
```
허용되는 작업:
- secretsmanager:GetSecretValue: 시크릿 값 조회

차단되는 작업:
- secretsmanager:PutSecretValue: 시크릿 값 수정
- secretsmanager:DeleteSecret: 시크릿 삭제
- secretsmanager:UpdateSecret: 시크릿 메타데이터 수정

보안 효과:
- Lambda 함수는 읽기만 가능
- 실수로 시크릿 수정/삭제 불가
- 공격자가 Lambda 함수 탈취해도 제한적 피해
```

#### 🔍 KMS 조건부 접근
**`ViaService` 조건**:
```json
"Condition": {
  "StringEquals": {
    "kms:ViaService": "secretsmanager.us-east-1.amazonaws.com"
  }
}
```

**보안 강화 효과**:
```
허용되는 경로:
Lambda → Secrets Manager → KMS → 복호화

차단되는 경로:
Lambda → KMS (직접) → 복호화

장점:
- KMS 키의 직접 사용 차단
- Secrets Manager를 통한 접근만 허용
- 추가 감사 추적 확보
- 세밀한 접근 제어
```

---

### 🔧 Lines 142-170: Secret Rotation Configuration
```hcl
# Automatic secret rotation (optional)
resource "aws_secretsmanager_secret_rotation" "oauth_rotation" {
  count = var.enable_secret_rotation && var.environment == "prod" ? 1 : 0
  
  secret_id           = aws_secretsmanager_secret.oauth_secrets.id
  rotation_lambda_arn = aws_lambda_function.secret_rotation[0].arn

  rotation_rules {
    automatically_after_days = 90
  }

  depends_on = [
    aws_lambda_permission.allow_secret_manager_invoke
  ]
}

# Lambda function for secret rotation
resource "aws_lambda_function" "secret_rotation" {
  count = var.enable_secret_rotation && var.environment == "prod" ? 1 : 0
  
  filename         = "secret-rotation-function.zip"
  function_name    = "${local.project_name}-secret-rotation"
  role            = aws_iam_role.secret_rotation[0].arn
  handler         = "index.handler"
  runtime         = "python3.9"
  timeout         = 300

  environment {
    variables = {
      SECRETS_MANAGER_ENDPOINT = "https://secretsmanager.${var.primary_region}.amazonaws.com"
    }
  }

  tags = merge(local.common_tags, {
    Function = "SecretRotation"
  })
}
```

#### 🔍 자동 회전 메커니즘
**90일 주기 회전**:
```
회전 프로세스:
Day 0: 새로운 시크릿 생성
Day 1-7: 테스트 기간 (새 시크릿 검증)
Day 8: 새 시크릿 활성화
Day 8+: 이전 시크릿 비활성화

OAuth 시크릿 회전:
1. Google/Facebook 개발자 콘솔에서 새 시크릿 생성
2. Secrets Manager에 새 값 저장
3. 애플리케이션에서 새 시크릿 테스트
4. 이전 시크릿 무효화

자동화 장점:
- 인적 오류 방지
- 정기적 보안 강화
- 컴플라이언스 준수
```

#### 🔍 회전 Lambda 함수
**시크릿 회전 로직**:
```python
import boto3
import json
import requests

def handler(event, context):
    """OAuth 시크릿 자동 회전"""
    
    secret_arn = event['SecretId']
    token = event['ClientRequestToken']
    step = event['Step']
    
    secrets_client = boto3.client('secretsmanager')
    
    if step == "createSecret":
        # 1단계: 새로운 시크릿 생성
        create_new_secret(secrets_client, secret_arn, token)
        
    elif step == "setSecret":
        # 2단계: 외부 서비스에 새 시크릿 등록
        set_secret_in_external_service(secrets_client, secret_arn, token)
        
    elif step == "testSecret":
        # 3단계: 새 시크릿으로 테스트
        test_new_secret(secrets_client, secret_arn, token)
        
    elif step == "finishSecret":
        # 4단계: 새 시크릿 활성화
        finish_secret_rotation(secrets_client, secret_arn, token)

def create_new_secret(secrets_client, secret_arn, token):
    """새로운 OAuth 시크릿 생성"""
    
    # 현재 시크릿 조회
    current_secret = secrets_client.get_secret_value(
        SecretId=secret_arn,
        VersionStage="AWSCURRENT"
    )
    
    current_values = json.loads(current_secret['SecretString'])
    
    # 새로운 시크릿 생성 (실제로는 OAuth 제공자 API 호출)
    new_values = {
        'google_client_secret': generate_new_google_secret(),
        'facebook_app_secret': generate_new_facebook_secret(),
        # 다른 제공자들...
    }
    
    # 새 버전으로 저장
    secrets_client.put_secret_value(
        SecretId=secret_arn,
        VersionId=token,
        SecretString=json.dumps(new_values),
        VersionStages=["AWSPENDING"]
    )

def test_new_secret(secrets_client, secret_arn, token):
    """새 시크릿으로 OAuth 인증 테스트"""
    
    pending_secret = secrets_client.get_secret_value(
        SecretId=secret_arn,
        VersionId=token,
        VersionStage="AWSPENDING"
    )
    
    new_values = json.loads(pending_secret['SecretString'])
    
    # Google OAuth 테스트
    if new_values.get('google_client_secret'):
        test_google_oauth(new_values['google_client_secret'])
    
    # Facebook OAuth 테스트
    if new_values.get('facebook_app_secret'):
        test_facebook_oauth(new_values['facebook_app_secret'])
```

---

### 🔧 Lines 172-195: Monitoring and Alerts
```hcl
# CloudWatch alarm for secret access
resource "aws_cloudwatch_metric_alarm" "secret_access_alarm" {
  alarm_name          = "${local.project_name}-unusual-secret-access"
  comparison_operator = "GreaterThanThreshold"
  evaluation_periods  = "2"
  metric_name         = "GetSecretValue"
  namespace           = "AWS/SecretsManager"
  period             = "300"
  statistic          = "Sum"
  threshold          = "100"  # More than 100 accesses in 5 minutes
  alarm_description  = "Unusual number of secret accesses detected"
  alarm_actions      = [aws_sns_topic.alerts.arn]

  dimensions = {
    SecretName = aws_secretsmanager_secret.oauth_secrets.name
  }

  tags = local.common_tags
}

# CloudWatch log group for secret access audit
resource "aws_cloudwatch_log_group" "secret_audit" {
  name              = "/aws/secretsmanager/${local.project_name}"
  retention_in_days = 90
  kms_key_id       = aws_kms_key.main.arn

  tags = local.common_tags
}
```

#### 🔍 비정상 접근 탐지
**임계값 100회/5분**:
```
정상적인 접근 패턴:
- Lambda 콜드 스타트: 1-5회/분
- 정기적 갱신: 10-20회/분
- 피크 트래픽: 50-80회/분

비정상적인 접근 패턴:
- DDoS 공격: 500+ 회/분
- 크롤링 공격: 200+ 회/분
- 설정 오류: 무한루프 접근

100회 임계값 근거:
- 정상 피크의 2배 수준
- False positive 최소화
- 실제 공격 신속 탐지
```

#### 🔍 감사 로그 수집
**CloudWatch Logs 통합**:
```
수집되는 정보:
- 누가: IAM 역할, 사용자
- 언제: 정확한 타임스탬프
- 무엇을: 어떤 시크릿 접근
- 어디서: IP 주소, 지역
- 어떻게: API 호출 방법

로그 예시:
{
  "timestamp": "2025-08-14T10:30:00Z",
  "secret_name": "watermark-dev-oauth-secrets",
  "principal": "arn:aws:iam::123456789012:role/lambda-upload-role",
  "source_ip": "52.94.133.42",
  "user_agent": "aws-sdk-python/1.26.0",
  "result": "SUCCESS"
}

보존 기간 90일:
- 규정 준수 요구사항
- 포렌식 분석 가능
- 패턴 분석 충분한 기간
```

---

## 🤔 설계 결정 분석

### 💡 시크릿 관리 전략

#### 1. **중앙집중식 vs 분산식**
```
선택: 중앙집중식 (Secrets Manager)

장점:
- 단일 진실의 원천
- 일관된 접근 제어
- 통합 감사 추적
- 자동 회전 지원

대안 (분산식):
- 환경변수: 보안 취약
- 설정 파일: 버전 관리 문제
- KMS 직접: 복잡성 증가
```

#### 2. **그룹화 vs 개별 관리**
```
선택: 관련 시크릿 그룹화

OAuth 시크릿:
- Google, Facebook 함께 저장
- 인증 관련 시크릿 통합 관리
- API 호출 횟수 최적화

데이터베이스 시크릿:
- 연결 정보 모두 포함
- 원자적 업데이트 보장
- 의존성 문제 해결
```

#### 3. **환경별 분리 전략**
```
시크릿 명명 패턴:
- dev: watermark-dev-oauth-secrets
- staging: watermark-staging-oauth-secrets  
- prod: watermark-prod-oauth-secrets

환경별 다른 정책:
- dev: 즉시 삭제 허용
- prod: 30일 복구 기간
- 권한 범위 분리
```

---

## ⚡ 실제 사용 시나리오

### 🚀 Lambda에서 시크릿 사용
```python
import boto3
import json
import functools

# 시크릿 캐싱 데코레이터
def cached_secret(secret_name, cache_time=300):
    """시크릿을 메모리에 캐싱하는 데코레이터"""
    cache = {}
    
    def decorator(func):
        @functools.wraps(func)
        def wrapper(*args, **kwargs):
            import time
            current_time = time.time()
            
            # 캐시 확인
            if (secret_name in cache and 
                current_time - cache[secret_name]['timestamp'] < cache_time):
                return cache[secret_name]['value']
            
            # 새로 조회
            secrets_client = boto3.client('secretsmanager')
            response = secrets_client.get_secret_value(SecretId=secret_name)
            secret_value = json.loads(response['SecretString'])
            
            # 캐시 저장
            cache[secret_name] = {
                'value': secret_value,
                'timestamp': current_time
            }
            
            return secret_value
        return wrapper
    return decorator

@cached_secret('watermark-dev-oauth-secrets')
def get_oauth_secrets():
    """OAuth 시크릿 조회 (캐시됨)"""
    pass

def handler(event, context):
    # 첫 번째 호출: Secrets Manager에서 조회
    secrets = get_oauth_secrets()
    
    # 두 번째 호출: 캐시에서 조회 (빠름)
    secrets_again = get_oauth_secrets()
    
    # Google OAuth 처리
    if secrets.get('google_client_secret'):
        process_google_oauth(secrets['google_client_secret'])
    
    # Facebook OAuth 처리  
    if secrets.get('facebook_app_secret'):
        process_facebook_oauth(secrets['facebook_app_secret'])
```

### 🚀 시크릿 회전 웹훅
```python
import boto3
import json
import requests
from datetime import datetime

def secret_rotation_handler(event, context):
    """시크릿 회전 처리"""
    
    secret_arn = event['SecretId']
    step = event['Step']
    token = event['ClientRequestToken']
    
    secrets_client = boto3.client('secretsmanager')
    
    try:
        if step == "createSecret":
            create_new_oauth_secrets(secrets_client, secret_arn, token)
        elif step == "setSecret":
            register_new_secrets_with_providers(secrets_client, secret_arn, token)
        elif step == "testSecret":
            test_oauth_functionality(secrets_client, secret_arn, token)
        elif step == "finishSecret":
            cleanup_old_secrets(secrets_client, secret_arn, token)
            
        return {"StatusCode": 200}
        
    except Exception as e:
        print(f"회전 실패: {e}")
        return {"StatusCode": 500, "Error": str(e)}

def create_new_oauth_secrets(secrets_client, secret_arn, token):
    """새로운 OAuth 시크릿 생성"""
    
    # 현재 시크릿 조회
    current = secrets_client.get_secret_value(
        SecretId=secret_arn,
        VersionStage="AWSCURRENT"
    )
    
    current_secrets = json.loads(current['SecretString'])
    
    # 새로운 시크릿 생성
    new_secrets = {}
    
    # Google 시크릿 회전
    if current_secrets.get('google_client_secret'):
        new_secrets['google_client_secret'] = rotate_google_secret(
            current_secrets['google_client_secret']
        )
    
    # Facebook 시크릿 회전
    if current_secrets.get('facebook_app_secret'):
        new_secrets['facebook_app_secret'] = rotate_facebook_secret(
            current_secrets['facebook_app_secret']
        )
    
    # 새 버전 저장
    secrets_client.put_secret_value(
        SecretId=secret_arn,
        VersionId=token,
        SecretString=json.dumps(new_secrets),
        VersionStages=["AWSPENDING"]
    )

def rotate_google_secret(current_secret):
    """Google OAuth 시크릿 회전"""
    
    # Google Cloud Console API 호출
    google_api_url = "https://oauth2.googleapis.com/token"
    
    # 서비스 계정으로 새 클라이언트 시크릿 생성
    # (실제로는 Google Cloud API 사용)
    
    new_secret = generate_secure_random_string(64)
    
    # Google 개발자 콘솔에 새 시크릿 등록
    register_response = requests.post(
        "https://console.developers.google.com/api/credentials",
        headers={
            "Authorization": f"Bearer {get_google_service_token()}",
            "Content-Type": "application/json"
        },
        json={
            "client_secret": new_secret,
            "project_id": "my-project-123456"
        }
    )
    
    if register_response.status_code == 200:
        return new_secret
    else:
        raise Exception(f"Google 시크릿 등록 실패: {register_response.text}")

def test_oauth_functionality(secrets_client, secret_arn, token):
    """새로운 시크릿으로 OAuth 테스트"""
    
    pending = secrets_client.get_secret_value(
        SecretId=secret_arn,
        VersionId=token,
        VersionStage="AWSPENDING"
    )
    
    new_secrets = json.loads(pending['SecretString'])
    
    # Google OAuth 테스트
    if new_secrets.get('google_client_secret'):
        test_result = test_google_oauth_flow(new_secrets['google_client_secret'])
        if not test_result:
            raise Exception("Google OAuth 테스트 실패")
    
    # Facebook OAuth 테스트
    if new_secrets.get('facebook_app_secret'):
        test_result = test_facebook_oauth_flow(new_secrets['facebook_app_secret'])
        if not test_result:
            raise Exception("Facebook OAuth 테스트 실패")
    
    print("모든 OAuth 테스트 통과")

def test_google_oauth_flow(client_secret):
    """Google OAuth 플로우 테스트"""
    try:
        # 테스트용 OAuth 플로우 실행
        auth_url = "https://accounts.google.com/o/oauth2/auth"
        token_url = "https://oauth2.googleapis.com/token"
        
        # 테스트 인증 코드로 토큰 교환 시도
        response = requests.post(token_url, data={
            'client_id': 'test-client-id',
            'client_secret': client_secret,
            'code': 'test-auth-code',
            'grant_type': 'authorization_code'
        })
        
        # 401이 아니면 시크릿이 유효함 (실제로는 더 정교한 테스트)
        return response.status_code != 401
        
    except Exception as e:
        print(f"Google OAuth 테스트 오류: {e}")
        return False
```

### 🚀 시크릿 접근 모니터링
```python
import boto3
import json
from datetime import datetime, timedelta

def secret_access_monitor(event, context):
    """시크릿 접근 패턴 모니터링"""
    
    cloudwatch = boto3.client('cloudwatch')
    
    # 최근 1시간 시크릿 접근 횟수 조회
    end_time = datetime.now()
    start_time = end_time - timedelta(hours=1)
    
    response = cloudwatch.get_metric_statistics(
        Namespace='AWS/SecretsManager',
        MetricName='GetSecretValue',
        Dimensions=[
            {
                'Name': 'SecretName',
                'Value': 'watermark-dev-oauth-secrets'
            }
        ],
        StartTime=start_time,
        EndTime=end_time,
        Period=300,  # 5분 간격
        Statistics=['Sum']
    )
    
    # 비정상 패턴 감지
    for datapoint in response['Datapoints']:
        access_count = datapoint['Sum']
        timestamp = datapoint['Timestamp']
        
        if access_count > 50:  # 5분에 50회 초과
            send_security_alert(
                f"비정상 시크릿 접근 감지: {access_count}회 ({timestamp})"
            )
    
    # 접근 패턴 분석
    total_accesses = sum(dp['Sum'] for dp in response['Datapoints'])
    
    return {
        'total_accesses': total_accesses,
        'time_period': '1 hour',
        'anomalies_detected': len([dp for dp in response['Datapoints'] if dp['Sum'] > 50])
    }

def send_security_alert(message):
    """보안 알림 발송"""
    sns = boto3.client('sns')
    
    sns.publish(
        TopicArn='arn:aws:sns:us-east-1:123456789012:security-alerts',
        Subject='🚨 시크릿 접근 이상 감지',
        Message=f"""
시간: {datetime.now().isoformat()}
내용: {message}

조치사항:
1. CloudTrail 로그 확인
2. 관련 Lambda 함수 점검
3. 필요시 시크릿 회전 실행
        """
    )
```

---

## 🔧 고급 보안 패턴

### 💼 시크릿 버전 관리
```python
class SecretVersionManager:
    """시크릿 버전 관리 클래스"""
    
    def __init__(self, secret_name):
        self.secret_name = secret_name
        self.secrets_client = boto3.client('secretsmanager')
    
    def get_current_version(self):
        """현재 활성 버전 조회"""
        response = self.secrets_client.get_secret_value(
            SecretId=self.secret_name,
            VersionStage="AWSCURRENT"
        )
        return {
            'version_id': response['VersionId'],
            'value': json.loads(response['SecretString']),
            'created_date': response['CreatedDate']
        }
    
    def get_pending_version(self):
        """대기 중인 버전 조회"""
        try:
            response = self.secrets_client.get_secret_value(
                SecretId=self.secret_name,
                VersionStage="AWSPENDING"
            )
            return {
                'version_id': response['VersionId'],
                'value': json.loads(response['SecretString']),
                'created_date': response['CreatedDate']
            }
        except self.secrets_client.exceptions.ResourceNotFoundException:
            return None
    
    def create_new_version(self, new_values):
        """새 버전 생성"""
        import uuid
        version_id = str(uuid.uuid4())
        
        self.secrets_client.put_secret_value(
            SecretId=self.secret_name,
            VersionId=version_id,
            SecretString=json.dumps(new_values),
            VersionStages=["AWSPENDING"]
        )
        
        return version_id
    
    def promote_pending_to_current(self):
        """대기 버전을 현재 버전으로 승격"""
        pending = self.get_pending_version()
        if not pending:
            raise ValueError("승격할 대기 버전이 없습니다")
        
        # AWSCURRENT 스테이지를 대기 버전으로 이동
        self.secrets_client.update_secret_version_stage(
            SecretId=self.secret_name,
            VersionStage="AWSCURRENT",
            MoveToVersionId=pending['version_id']
        )
        
        return pending['version_id']

# 사용 예시
def gradual_secret_rollout():
    """점진적 시크릿 롤아웃"""
    
    manager = SecretVersionManager('watermark-dev-oauth-secrets')
    
    # 새 시크릿 생성
    new_secrets = {
        'google_client_secret': 'new-google-secret',
        'facebook_app_secret': 'new-facebook-secret'
    }
    
    new_version_id = manager.create_new_version(new_secrets)
    print(f"새 버전 생성: {new_version_id}")
    
    # 카나리 테스트 (소량 트래픽으로 테스트)
    if canary_test_passed():
        # 전체 트래픽으로 승격
        manager.promote_pending_to_current()
        print("새 시크릿이 활성화되었습니다")
    else:
        print("카나리 테스트 실패, 롤백합니다")
```

### 💼 교차 계정 시크릿 공유
```hcl
# 다른 AWS 계정과 시크릿 공유
resource "aws_secretsmanager_secret_policy" "cross_account_access" {
  secret_arn = aws_secretsmanager_secret.oauth_secrets.arn

  policy = jsonencode({
    Version = "2012-10-17"
    Statement = [
      {
        Effect = "Allow"
        Principal = {
          AWS = [
            "arn:aws:iam::STAGING-ACCOUNT-ID:root",
            "arn:aws:iam::DEV-ACCOUNT-ID:root"
          ]
        }
        Action = "secretsmanager:GetSecretValue"
        Resource = "*"
        Condition = {
          StringEquals = {
            "secretsmanager:ResourceTag/Environment" = ["staging", "dev"]
          }
        }
      }
    ]
  })
}
```

### 💼 시크릿 감사 및 컴플라이언스
```python
def audit_secret_access():
    """시크릿 접근 감사"""
    
    cloudtrail = boto3.client('cloudtrail')
    
    # 최근 30일간 시크릿 접근 로그 조회
    end_time = datetime.now()
    start_time = end_time - timedelta(days=30)
    
    events = cloudtrail.lookup_events(
        LookupAttributes=[
            {
                'AttributeKey': 'EventName',
                'AttributeValue': 'GetSecretValue'
            }
        ],
        StartTime=start_time,
        EndTime=end_time
    )
    
    # 감사 리포트 생성
    audit_report = {
        'period': f"{start_time.date()} to {end_time.date()}",
        'total_accesses': len(events['Events']),
        'unique_users': set(),
        'access_by_service': {},
        'suspicious_activities': []
    }
    
    for event in events['Events']:
        user = event.get('Username', 'Unknown')
        source_ip = event.get('SourceIPAddress', 'Unknown')
        user_agent = event.get('UserAgent', 'Unknown')
        
        audit_report['unique_users'].add(user)
        
        # 서비스별 집계
        if 'lambda' in user_agent.lower():
            service = 'Lambda'
        elif 'ecs' in user_agent.lower():
            service = 'ECS'
        else:
            service = 'Other'
        
        audit_report['access_by_service'][service] = \
            audit_report['access_by_service'].get(service, 0) + 1
        
        # 의심스러운 활동 감지
        if detect_suspicious_activity(event):
            audit_report['suspicious_activities'].append({
                'user': user,
                'ip': source_ip,
                'time': event['EventTime'],
                'reason': 'Unusual access pattern'
            })
    
    # 리포트 저장
    save_audit_report(audit_report)
    
    return audit_report

def detect_suspicious_activity(event):
    """의심스러운 활동 감지"""
    
    # 비정상적인 IP 범위
    suspicious_ips = ['192.168.', '10.0.', '172.16.']
    source_ip = event.get('SourceIPAddress', '')
    
    # 업무시간 외 접근
    event_time = event['EventTime']
    if event_time.hour < 6 or event_time.hour > 22:
        return True
    
    # 의심스러운 IP에서 접근
    if any(source_ip.startswith(ip) for ip in suspicious_ips):
        return True
    
    return False
```

---

## ❗ 주의사항

### ⚠️ 시크릿 노출 방지
```python
# ❌ 위험: 로그에 시크릿 출력
def dangerous_logging():
    secrets = get_oauth_secrets()
    print(f"Retrieved secrets: {secrets}")  # 시크릿이 로그에 기록됨!

# ✅ 안전: 시크릿 내용 마스킹
def safe_logging():
    secrets = get_oauth_secrets()
    masked_secrets = {
        key: value[:4] + '*' * (len(value) - 4) if value else ''
        for key, value in secrets.items()
    }
    print(f"Retrieved secrets: {masked_secrets}")
```

### ⚠️ 캐시 보안
```python
# ❌ 위험: 메모리에 시크릿 장시간 보관
class UnsafeCache:
    def __init__(self):
        self.cache = {}  # 시크릿이 프로세스 종료까지 메모리에 남음
    
    def get_secret(self, name):
        if name not in self.cache:
            self.cache[name] = fetch_secret(name)
        return self.cache[name]

# ✅ 안전: TTL 기반 캐시
class SafeCache:
    def __init__(self, ttl=300):
        self.cache = {}
        self.ttl = ttl
    
    def get_secret(self, name):
        import time
        current_time = time.time()
        
        if (name in self.cache and 
            current_time - self.cache[name]['timestamp'] < self.ttl):
            return self.cache[name]['value']
        
        # TTL 만료시 캐시에서 제거
        if name in self.cache:
            del self.cache[name]
        
        value = fetch_secret(name)
        self.cache[name] = {
            'value': value,
            'timestamp': current_time
        }
        
        return value
```

### ⚠️ 에러 처리
```python
# ❌ 위험: 시크릿 관련 에러 정보 노출
def dangerous_error_handling():
    try:
        secret = secrets_client.get_secret_value(SecretId='wrong-secret-name')
    except Exception as e:
        print(f"Error details: {e}")  # 에러 메시지에 민감 정보 포함 가능

# ✅ 안전: 일반적인 에러 메시지만 노출
def safe_error_handling():
    try:
        secret = secrets_client.get_secret_value(SecretId='wrong-secret-name')
    except secrets_client.exceptions.ResourceNotFoundException:
        print("Secret not found")
    except secrets_client.exceptions.AccessDeniedException:
        print("Access denied to secret")
    except Exception as e:
        print("Failed to retrieve secret")
        # 상세 에러는 로그에만 기록 (CloudWatch 등)
        logger.error(f"Secret retrieval error: {str(e)}")
```

---

## 💡 Pro Tips

### 🎯 성능 최적화
```python
# 배치 시크릿 조회
def get_multiple_secrets(secret_names):
    """여러 시크릿을 효율적으로 조회"""
    from concurrent.futures import ThreadPoolExecutor, as_completed
    
    secrets_client = boto3.client('secretsmanager')
    results = {}
    
    def get_single_secret(secret_name):
        response = secrets_client.get_secret_value(SecretId=secret_name)
        return secret_name, json.loads(response['SecretString'])
    
    # 병렬로 조회 (API 제한 고려해서 최대 5개)
    with ThreadPoolExecutor(max_workers=min(len(secret_names), 5)) as executor:
        futures = {executor.submit(get_single_secret, name): name 
                  for name in secret_names}
        
        for future in as_completed(futures):
            try:
                name, value = future.result()
                results[name] = value
            except Exception as e:
                print(f"Failed to get secret {futures[future]}: {e}")
    
    return results
```

### 🎯 개발 도구
```bash
#!/bin/bash
# 시크릿 관리 유틸리티 스크립트

# 시크릿 값 안전하게 업데이트
update_secret() {
    local secret_name=$1
    local key=$2
    local new_value=$3
    
    # 현재 시크릿 조회
    current=$(aws secretsmanager get-secret-value \
        --secret-id "$secret_name" \
        --query SecretString --output text)
    
    # JSON 업데이트
    updated=$(echo "$current" | jq --arg key "$key" --arg value "$new_value" \
        '.[$key] = $value')
    
    # 새 버전 업로드
    aws secretsmanager put-secret-value \
        --secret-id "$secret_name" \
        --secret-string "$updated"
    
    echo "Secret $secret_name updated: $key"
}

# 시크릿 백업
backup_secrets() {
    local backup_dir="./secret-backups/$(date +%Y%m%d)"
    mkdir -p "$backup_dir"
    
    # 모든 시크릿 목록 조회
    aws secretsmanager list-secrets \
        --query 'SecretList[].Name' \
        --output text | while read secret_name; do
        
        # 메타데이터만 백업 (값은 제외)
        aws secretsmanager describe-secret \
            --secret-id "$secret_name" > "$backup_dir/${secret_name}.json"
        
        echo "Backed up metadata: $secret_name"
    done
}

# 사용 예시
# update_secret "watermark-dev-oauth-secrets" "google_client_secret" "new-secret-value"
# backup_secrets
```

### 🎯 모니터링 대시보드
```python
def create_secrets_dashboard():
    """시크릿 관리 대시보드 데이터"""
    
    secrets_client = boto3.client('secretsmanager')
    cloudwatch = boto3.client('cloudwatch')
    
    # 모든 시크릿 목록
    secrets_list = secrets_client.list_secrets()
    
    dashboard_data = {
        'secrets_summary': {
            'total_secrets': len(secrets_list['SecretList']),
            'secrets_with_rotation': 0,
            'secrets_near_expiry': 0
        },
        'access_metrics': {},
        'security_status': {}
    }
    
    for secret in secrets_list['SecretList']:
        secret_name = secret['Name']
        
        # 회전 설정 확인
        if secret.get('RotationEnabled'):
            dashboard_data['secrets_summary']['secrets_with_rotation'] += 1
        
        # 접근 메트릭 조회
        try:
            metrics = cloudwatch.get_metric_statistics(
                Namespace='AWS/SecretsManager',
                MetricName='GetSecretValue',
                Dimensions=[{'Name': 'SecretName', 'Value': secret_name}],
                StartTime=datetime.now() - timedelta(hours=24),
                EndTime=datetime.now(),
                Period=3600,
                Statistics=['Sum']
            )
            
            total_accesses = sum(dp['Sum'] for dp in metrics['Datapoints'])
            dashboard_data['access_metrics'][secret_name] = total_accesses
            
        except Exception as e:
            print(f"메트릭 조회 실패 {secret_name}: {e}")
    
    return dashboard_data
```

---

**다음 파일**: [`11-waf.md`](./11-waf.md) - 웹 애플리케이션 방화벽과 보안 필터링 완전 분석
