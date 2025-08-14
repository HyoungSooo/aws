# 🚀 07. API Gateway - REST API의 완전 분석

> **파일 역할**: AWS API Gateway를 통한 RESTful API 구성 및 보안 설정

## 🔍 파일 개요

`api-gateway.tf`는 우리 애플리케이션의 **진입점**입니다. 모든 클라이언트 요청이 여기를 통해 들어오며, 다음을 담당합니다:

- **REST API 생성** - HTTP 엔드포인트 제공
- **인증 및 인가** - Cognito를 통한 사용자 검증
- **요청 라우팅** - 각 경로별 Lambda 함수 연결
- **CORS 설정** - 웹 애플리케이션 지원
- **보안 강화** - WAF 및 커스텀 헤더 검증

---

## 📚 라인바이라인 분석

### 🔧 Lines 1-12: REST API 생성
```hcl
# API Gateway Configuration

# API Gateway REST API
resource "aws_api_gateway_rest_api" "main" {
  name        = "${local.project_name}-api"
  description = "Image Watermark Serverless API"

  endpoint_configuration {
    types = ["REGIONAL"]
  }

  tags = local.common_tags
}
```

#### 🔍 Line 4: `aws_api_gateway_rest_api` 리소스
**API Gateway 타입 선택**:
- **REST API** (우리 선택) vs **HTTP API**
- REST API = 더 많은 기능, 조금 더 비쌈
- HTTP API = 빠르고 저렴, 기본 기능만

#### 🔍 Line 5: `name = "${local.project_name}-api"`
**실제 결과**: `"watermark-serverless-api"`
**AWS 콘솔에서 보이는 이름**: 개발자가 API를 식별하는 용도

#### 🔍 Lines 8-10: `endpoint_configuration`
```hcl
endpoint_configuration {
  types = ["REGIONAL"]
}
```

**🌍 API Gateway Endpoint 타입 완전 가이드:**

#### **REGIONAL (우리 선택)**
```
동작 방식:
Client → [인터넷] → [특정 리전 API Gateway] → Lambda
```

**특징**:
- 특정 AWS 리전에서만 동작 (우리는 us-east-1)
- 해당 리전과 가까운 사용자에게 빠른 응답
- CloudFront와 조합 시 글로벌 성능 확보
- 비용 효율적

**실제 URL 형태**:
```
https://abc123def.execute-api.us-east-1.amazonaws.com/dev/images/list
```

#### **EDGE (대안)**
```
동작 방식:
Client → [CloudFront Edge] → [us-east-1 API Gateway] → Lambda
```

**특징**:
- AWS가 자동으로 전 세계 CloudFront에 배포
- 어디서든 빠른 응답
- 모든 요청이 최종적으로 us-east-1로 라우팅
- 더 비싸지만 글로벌 성능 최적

**실제 URL 형태**:
```
https://abc123def.execute-api.amazonaws.com/dev/images/list
```

#### **PRIVATE (보안 최우선)**
```
동작 방식:
VPC 내부 리소스 → [VPC Endpoint] → API Gateway → Lambda
```

**특징**:
- 인터넷에서 접근 불가
- VPC 내부에서만 사용 가능
- 극도로 높은 보안
- 내부 마이크로서비스용

**🤔 왜 REGIONAL을 선택했을까?**
1. **별도 CloudFront 사용**: 우리는 `cloudfront.tf`에서 자체 CDN 구성
2. **DR 전략**: Route53으로 리전별 Failover 구현
3. **비용 효율**: EDGE보다 30-50% 저렴
4. **세밀한 제어**: CloudFront 설정을 직접 관리

---

### 🔧 Lines 15-49: API 배포 (Deployment)
```hcl
resource "aws_api_gateway_deployment" "main" {
  depends_on = [
    aws_api_gateway_method.auth_login,
    aws_api_gateway_method.images_list,
    aws_api_gateway_method.images_upload,
    aws_api_gateway_method.images_download,
    aws_api_gateway_method.images_watermark,
    aws_api_gateway_method.health
  ]

  rest_api_id = aws_api_gateway_rest_api.main.id

  triggers = {
    redeployment = sha1(jsonencode([
      aws_api_gateway_resource.auth.id,
      aws_api_gateway_resource.images.id,
      aws_api_gateway_resource.health.id,
      aws_api_gateway_method.auth_login.id,
      aws_api_gateway_method.images_list.id,
      aws_api_gateway_method.images_upload.id,
      aws_api_gateway_method.images_download.id,
      aws_api_gateway_method.images_watermark.id,
      aws_api_gateway_method.health.id,
      aws_api_gateway_integration.auth_login.id,
      aws_api_gateway_integration.images_list.id,
      aws_api_gateway_integration.images_upload.id,
      aws_api_gateway_integration.images_download.id,
      aws_api_gateway_integration.images_watermark.id,
      aws_api_gateway_integration.health.id,
    ]))
  }

  lifecycle {
    create_before_destroy = true
  }
}
```

#### 🔍 API Gateway의 특별한 구조
**API Gateway 구성 요소**:
```
1. REST API (전체 API)
   └── 2. Resource (/auth, /images)
       └── 3. Method (GET, POST)
           └── 4. Integration (Lambda 연결)
               └── 5. Deployment (실제 배포)
```

**🤔 왜 이렇게 복잡할까?**
- API Gateway는 **변경사항을 자동으로 반영하지 않음**
- Method 수정 → **수동으로 Deployment 재실행** 필요
- 웹 서버와 달리 **명시적 배포 단계** 필요

#### 🔍 Lines 16-23: `depends_on` 배열
**의존성 관리**:
```
순서가 중요한 이유:
1. Method가 없는데 Deployment 하면? → 실패
2. Integration이 없는데 Deployment 하면? → 404 에러
3. 모든 구성 완료 후 Deployment → 성공
```

**Terraform의 기본 동작**:
- 일반적으로 리소스들을 **병렬 생성**
- 성능은 좋지만 순서 보장 안 됨
- `depends_on`으로 순서 강제

#### 🔍 Lines 27-38: `triggers` 시스템
**핵심 문제**:
```
Method 수정 후:
- API Gateway에는 변경사항 반영됨
- 하지만 Deployment는 재실행 안 됨
- 결과: 실제 API는 여전히 예전 버전
```

**Triggers 해결책**:
```hcl
triggers = {
  redeployment = sha1(jsonencode([
    aws_api_gateway_resource.auth.id,        # 리소스 ID
    aws_api_gateway_method.auth_login.id,    # 메서드 ID
    aws_api_gateway_integration.auth_login.id # 통합 ID
  ]))
}
```

**⚡ 실제 동작 과정**:
```
1. 현재 상태: 모든 리소스 ID 수집
   ["resource-123", "method-456", "integration-789"]

2. SHA1 해시 계산
   sha1("["resource-123","method-456","integration-789"]")
   = "abc123def456"

3. Method 수정시
   method-456 → method-999로 변경

4. 새로운 해시 계산
   sha1("["resource-123","method-999","integration-789"]")
   = "xyz789abc123" (변경됨!)

5. Terraform이 변경 감지
   → Deployment 자동 재실행
   → 변경사항 즉시 반영
```

#### 🔍 Lines 40-42: `lifecycle` 블록
```hcl
lifecycle {
  create_before_destroy = true
}
```

**무중단 배포 보장**:
```
기본 동작 (create_before_destroy = false):
1. 기존 Deployment 삭제
2. ❌ API 서비스 중단 (몇 초~몇 분)
3. 새 Deployment 생성  
4. ✅ 서비스 복구

우리 설정 (create_before_destroy = true):
1. 새 Deployment 생성
2. ✅ 기존 API 계속 동작
3. 새 Deployment 준비 완료
4. 기존 Deployment 삭제
5. ✅ 전체 과정에서 서비스 중단 없음
```

---

### 🔧 Lines 51-83: API Gateway Stage
```hcl
resource "aws_api_gateway_stage" "main" {
  deployment_id = aws_api_gateway_deployment.main.id
  rest_api_id   = aws_api_gateway_rest_api.main.id
  stage_name    = var.environment

  # Enable detailed monitoring
  xray_tracing_enabled = var.enable_xray_tracing

  # Throttling settings
  throttle_settings {
    burst_limit = 200
    rate_limit  = 100
  }

  # Access logging
  access_log_settings {
    destination_arn = aws_cloudwatch_log_group.api_gateway.arn
    format = jsonencode({
      requestId      = "$context.requestId"
      ip             = "$context.identity.sourceIp"
      caller         = "$context.identity.caller"
      user           = "$context.identity.user"
      requestTime    = "$context.requestTime"
      httpMethod     = "$context.httpMethod"
      resourcePath   = "$context.resourcePath"
      status         = "$context.status"
      protocol       = "$context.protocol"
      responseLength = "$context.responseLength"
      error          = "$context.error.message"
      errorType      = "$context.error.messageString"
    })
  }

  tags = local.common_tags
}
```

#### 🔍 Stage 개념
**Stage = 배포 환경**:
```
같은 API의 여러 버전을 동시에 운영:
- dev.api.example.com    (개발)
- staging.api.example.com (테스트)  
- prod.api.example.com   (운영)
```

#### 🔍 Line 54: `stage_name = var.environment`
**실제 URL 구성**:
```
Base URL: https://abc123.execute-api.us-east-1.amazonaws.com
Stage: /dev (var.environment = "dev")
Path: /images/list

Full URL: https://abc123.execute-api.us-east-1.amazonaws.com/dev/images/list
```

#### 🔍 Line 57: `xray_tracing_enabled = var.enable_xray_tracing`
**X-Ray 분산 트레이싱**:
```
요청 플로우 추적:
Client → API Gateway → Lambda → S3 → Response

각 단계별 소요 시간과 에러 추적 가능
성능 병목 지점 자동 식별
```

#### 🔍 Lines 60-63: `throttle_settings`
```hcl
throttle_settings {
  burst_limit = 200  # 순간 최대 요청수
  rate_limit  = 100  # 초당 평균 요청수
}
```

**⚡ 실제 동작**:
```
정상 상황:
- 초당 100개 요청 → 모두 처리

급증 상황:
- 1초에 200개 요청 → 모두 처리 (버스트 허용)
- 계속 200개 요청 → 100개만 처리, 나머지는 429 에러

DDoS 공격 방어:
- 대량 요청 자동 차단
- 서버 리소스 보호
```

#### 🔍 Lines 66-80: `access_log_settings`
**구조화된 로깅**:
```json
{
  "requestId": "12345678-1234-1234-1234-123456789012",
  "ip": "203.0.113.1",
  "caller": "user123",
  "user": "john@example.com",
  "requestTime": "09/Apr/2015:12:34:56 +0000",
  "httpMethod": "POST",
  "resourcePath": "/images/upload",
  "status": "200",
  "protocol": "HTTP/1.1",
  "responseLength": "1024",
  "error": null,
  "errorType": null
}
```

**활용 사례**:
```bash
# 에러 로그만 필터링
aws logs filter-log-events \
  --log-group-name "/aws/apigateway/watermark-serverless" \
  --filter-pattern "{ $.status >= 400 }"

# 특정 사용자 요청만 추적  
aws logs filter-log-events \
  --filter-pattern "{ $.user = \"john@example.com\" }"
```

---

### 🔧 Lines 120-140: API Resources (경로 정의)
```hcl
# Resources
resource "aws_api_gateway_resource" "auth" {
  rest_api_id = aws_api_gateway_rest_api.main.id
  parent_id   = aws_api_gateway_rest_api.main.root_resource_id
  path_part   = "auth"
}

resource "aws_api_gateway_resource" "auth_login" {
  rest_api_id = aws_api_gateway_rest_api.main.id
  parent_id   = aws_api_gateway_resource.auth.id
  path_part   = "login"
}

resource "aws_api_gateway_resource" "images" {
  rest_api_id = aws_api_gateway_rest_api.main.id
  parent_id   = aws_api_gateway_rest_api.main.root_resource_id
  path_part   = "images"
}
```

#### 🔍 API Gateway Resource 구조
**계층적 경로 구성**:
```
/ (root_resource_id)
├── /auth
│   └── /auth/login      ← POST /auth/login
├── /images
│   ├── /images/list     ← GET /images/list
│   ├── /images/upload   ← POST /images/upload
│   └── /images/{id}
│       ├── /images/{id}/download  ← GET /images/123/download
│       └── /images/{id}/watermark ← POST /images/123/watermark
└── /health              ← GET /health
```

#### 🔍 Line 123: `parent_id = aws_api_gateway_rest_api.main.root_resource_id`
**Root Resource**:
- 모든 API는 암묵적으로 root resource(`/`)를 가짐
- `/auth`, `/images`는 root의 하위 리소스
- `root_resource_id`는 API 생성시 자동 생성

#### 🔍 Line 128: `parent_id = aws_api_gateway_resource.auth.id`
**중첩 리소스**:
- `/auth/login`에서 `login`은 `auth`의 하위
- `parent_id`로 계층 관계 정의
- URL 경로가 자동으로 조합됨

---

### 🔧 Lines 160-180: HTTP Methods 정의
```hcl
# Methods
resource "aws_api_gateway_method" "auth_login" {
  rest_api_id   = aws_api_gateway_rest_api.main.id
  resource_id   = aws_api_gateway_resource.auth_login.id
  http_method   = "POST"
  authorization = "NONE"

  request_validator_id = aws_api_gateway_request_validator.main.id
  
  request_models = {
    "application/json" = aws_api_gateway_model.login_request.name
  }
}
```

#### 🔍 HTTP Method 구성 요소
**필수 속성들**:
- **`resource_id`**: 어떤 경로에 연결할지
- **`http_method`**: GET, POST, PUT, DELETE 등
- **`authorization`**: 인증 방식

#### 🔍 Line 165: `authorization = "NONE"`
**인증 타입들**:
```hcl
# 1. 인증 없음 (로그인 엔드포인트용)
authorization = "NONE"

# 2. Cognito 인증 (보호된 엔드포인트용)  
authorization = "COGNITO_USER_POOLS"
authorizer_id = aws_api_gateway_authorizer.cognito.id

# 3. Lambda 인증 (커스텀 로직)
authorization = "CUSTOM"
authorizer_id = aws_api_gateway_authorizer.lambda.id

# 4. IAM 인증 (AWS 리소스간 통신)
authorization = "AWS_IAM"
```

#### 🔍 Lines 167-171: Request Validation
```hcl
request_validator_id = aws_api_gateway_request_validator.main.id

request_models = {
  "application/json" = aws_api_gateway_model.login_request.name
}
```

**요청 검증 시스템**:
```
클라이언트 요청 → API Gateway에서 사전 검증 → Lambda로 전달

검증 실패시:
- 400 Bad Request 즉시 반환
- Lambda 실행 안 됨 (비용 절약)
- 에러 메시지 자동 생성
```

**Model 예시**:
```json
{
  "type": "object",
  "properties": {
    "username": {"type": "string"},
    "password": {"type": "string"}
  },
  "required": ["username", "password"]
}
```

---

### 🔧 Lines 200-220: 보호된 엔드포인트
```hcl
resource "aws_api_gateway_method" "images_list" {
  rest_api_id   = aws_api_gateway_rest_api.main.id
  resource_id   = aws_api_gateway_resource.images_list.id
  http_method   = "GET"
  authorization = "COGNITO_USER_POOLS"
  authorizer_id = aws_api_gateway_authorizer.cognito.id

  request_parameters = {
    "method.request.header.${var.custom_header_name}" = true
  }
}
```

#### 🔍 Line 205: `authorization = "COGNITO_USER_POOLS"`
**인증 플로우**:
```
1. 클라이언트가 JWT 토큰과 함께 요청
   Authorization: Bearer eyJ0eXAiOiJKV1QiLCJhbGciOiJSUzI1NiJ9...

2. API Gateway가 Cognito에서 토큰 검증
   - 토큰 유효성 확인
   - 만료 시간 체크
   - 서명 검증

3. 검증 성공시 Lambda로 요청 전달
4. 검증 실패시 401 Unauthorized 반환
```

#### 🔍 Lines 208-210: Custom Header 검증
```hcl
request_parameters = {
  "method.request.header.${var.custom_header_name}" = true
}
```

**이중 보안 시스템**:
```
1차 방어: WAF에서 커스텀 헤더 검증
- CloudFront → API Gateway 요청만 허용
- 헤더 값은 Secrets Manager에서 관리

2차 방어: Cognito JWT 토큰 검증  
- 인증된 사용자만 접근 허용

결과: 외부에서 직접 API 호출 불가능
```

---

### 🔧 Lines 250-270: Cognito Authorizer
```hcl
resource "aws_api_gateway_authorizer" "cognito" {
  name          = "${local.project_name}-cognito-authorizer"
  rest_api_id   = aws_api_gateway_rest_api.main.id
  type          = "COGNITO_USER_POOLS"
  provider_arns = [aws_cognito_user_pool.main.arn]
}
```

#### 🔍 Authorizer 역할
**중앙집중식 인증**:
```
각 Method마다 인증 로직 작성 대신:
→ Authorizer 한 번 정의
→ 여러 Method에서 재사용
→ 일관된 인증 정책
```

#### 🔍 Line 254: `provider_arns = [aws_cognito_user_pool.main.arn]`
**User Pool 연결**:
- 특정 Cognito User Pool과 연결
- 해당 User Pool에서 발급한 토큰만 인정
- 여러 User Pool 지원 가능 (배열)

---

### 🔧 Lines 320-380: Lambda Integration
```hcl
resource "aws_api_gateway_integration" "auth_login" {
  rest_api_id             = aws_api_gateway_rest_api.main.id
  resource_id             = aws_api_gateway_resource.auth_login.id
  http_method             = aws_api_gateway_method.auth_login.http_method
  integration_http_method = "POST"
  type                    = "AWS_PROXY"
  uri                     = aws_lambda_function.api_handler.invoke_arn
}
```

#### 🔍 Integration 타입들
**AWS_PROXY (우리 선택)**:
```
장점:
- Lambda가 전체 HTTP 요청 객체 받음
- 응답 형식도 Lambda에서 완전 제어
- 가장 유연함

단점:  
- Lambda에서 HTTP 응답 형식 맞춰야 함
```

**AWS (대안)**:
```
장점:
- API Gateway에서 요청/응답 변환
- Lambda는 비즈니스 로직만 처리

단점:
- 복잡한 매핑 템플릿 필요
- 유연성 제한
```

#### 🔍 Line 326: `integration_http_method = "POST"`
**❗ 중요한 주의사항**:
```
Method의 http_method ≠ Integration의 integration_http_method

Method: "GET"                    ← 클라이언트가 사용하는 방식
Integration: "POST"              ← Lambda 호출할 때 사용하는 방식

Lambda는 항상 POST로 호출됨!
```

#### 🔍 Line 328: `uri = aws_lambda_function.api_handler.invoke_arn`
**Lambda 호출 URI**:
```
형식: arn:aws:apigateway:{region}:lambda:path/2015-03-31/functions/{function_arn}/invocations

실제 예시:
arn:aws:apigateway:us-east-1:lambda:path/2015-03-31/functions/arn:aws:lambda:us-east-1:123456789012:function:watermark-serverless-api-handler/invocations
```

---

### 🔧 Lines 400-417: CORS 설정
```hcl
resource "aws_api_gateway_method" "cors" {
  count         = length(local.cors_resources)
  rest_api_id   = aws_api_gateway_rest_api.main.id
  resource_id   = local.cors_resources[count.index]
  http_method   = "OPTIONS"
  authorization = "NONE"
}

resource "aws_api_gateway_integration" "cors" {
  count       = length(local.cors_resources)
  rest_api_id = aws_api_gateway_rest_api.main.id
  resource_id = local.cors_resources[count.index]
  http_method = aws_api_gateway_method.cors[count.index].http_method
  type        = "MOCK"

  request_templates = {
    "application/json" = jsonencode({
      statusCode = 200
    })
  }
}
```

#### 🔍 CORS (Cross-Origin Resource Sharing)
**브라우저 보안 정책**:
```
문제 상황:
프론트엔드: https://myapp.com
API: https://api.myapp.com

브라우저가 다른 도메인 API 호출 차단 → CORS 에러
```

**해결책**:
```
1. 브라우저가 먼저 OPTIONS 요청 전송 (Preflight)
2. API에서 허용된 도메인인지 확인 응답
3. 확인되면 실제 요청 전송
```

#### 🔍 CORS Headers
```hcl
response_parameters = {
  "method.response.header.Access-Control-Allow-Headers" = "'Content-Type,X-Amz-Date,Authorization,X-Api-Key,X-Amz-Security-Token,${var.custom_header_name}'"
  "method.response.header.Access-Control-Allow-Methods" = "'GET,OPTIONS,POST,PUT,DELETE'"
  "method.response.header.Access-Control-Allow-Origin"  = "'*'"
}
```

**각 헤더의 의미**:
- **Allow-Headers**: 클라이언트가 보낼 수 있는 헤더들
- **Allow-Methods**: 허용되는 HTTP 메서드들  
- **Allow-Origin**: 허용되는 도메인들 (`*` = 모든 도메인)

---

## 🤔 설계 결정 분석

### 💡 아키텍처 선택 이유

#### 1. **REGIONAL + CloudFront 조합**
```
EDGE API Gateway 대신 REGIONAL + CloudFront:

장점:
- 더 저렴한 비용
- CloudFront 설정 완전 제어
- 캐싱 정책 세밀 조정
- Lambda@Edge 활용 가능

단점:
- 설정 복잡성 증가
- 초기 구성 시간 더 필요
```

#### 2. **AWS_PROXY Integration**
```
AWS_PROXY 선택 이유:
- Lambda에서 모든 HTTP 요청 정보 접근
- 동적 응답 헤더 설정 가능
- 에러 처리 완전 제어
- 개발 유연성 최대화
```

#### 3. **Cognito + Custom Header**
```
이중 보안 시스템:
- Cognito: 사용자 인증
- Custom Header: API 접근 경로 제한

결과:
- 인증된 사용자만 접근
- CloudFront를 통한 요청만 허용
- DDoS 및 직접 API 호출 방어
```

---

## ⚡ 실제 동작 시나리오

### 🚀 정상적인 API 호출
```
1. 클라이언트: POST /auth/login
   → Body: {"username": "john", "password": "secret"}

2. API Gateway: 
   → Request Validation 통과
   → Lambda 함수 호출

3. Lambda: 
   → Cognito에서 사용자 인증
   → JWT 토큰 생성 후 반환

4. 응답: 
   → Status: 200
   → Body: {"token": "eyJ0eXAi..."}
```

### 🚀 보호된 리소스 접근
```
1. 클라이언트: GET /images/list
   → Headers: 
     - Authorization: Bearer eyJ0eXAi...
     - X-Custom-Auth-Header: secret-value

2. API Gateway:
   → Custom Header 검증 (WAF에서 이미 통과)
   → JWT 토큰 Cognito 검증
   → 검증 성공 시 Lambda 호출

3. Lambda:
   → 사용자 ID 추출
   → S3에서 해당 사용자 이미지 목록 조회
   → JSON 응답 생성

4. 응답:
   → Status: 200  
   → Body: {"images": [...]}
```

### 🚀 에러 시나리오들
```
❌ 잘못된 요청 형식:
Request: POST /auth/login {"user": "john"}  # password 누락
Response: 400 Bad Request (Request Validation 실패)

❌ 인증 토큰 없음:
Request: GET /images/list (Authorization 헤더 없음)
Response: 401 Unauthorized (Cognito Authorizer 차단)

❌ 커스텀 헤더 없음:
Request: GET /images/list (X-Custom-Auth-Header 없음)  
Response: 403 Forbidden (WAF 차단)

❌ 만료된 토큰:
Request: GET /images/list (만료된 JWT)
Response: 401 Unauthorized (Cognito에서 토큰 검증 실패)
```

---

## 🔧 커스터마이징 가이드

### 💼 새로운 API 엔드포인트 추가

#### 1. Resource 추가
```hcl
resource "aws_api_gateway_resource" "users" {
  rest_api_id = aws_api_gateway_rest_api.main.id
  parent_id   = aws_api_gateway_rest_api.main.root_resource_id
  path_part   = "users"
}
```

#### 2. Method 추가
```hcl
resource "aws_api_gateway_method" "users_get" {
  rest_api_id   = aws_api_gateway_rest_api.main.id
  resource_id   = aws_api_gateway_resource.users.id
  http_method   = "GET"
  authorization = "COGNITO_USER_POOLS"
  authorizer_id = aws_api_gateway_authorizer.cognito.id
}
```

#### 3. Integration 추가
```hcl
resource "aws_api_gateway_integration" "users_get" {
  rest_api_id             = aws_api_gateway_rest_api.main.id
  resource_id             = aws_api_gateway_resource.users.id
  http_method             = aws_api_gateway_method.users_get.http_method
  integration_http_method = "POST"
  type                    = "AWS_PROXY"
  uri                     = aws_lambda_function.api_handler.invoke_arn
}
```

#### 4. Deployment Trigger 업데이트
```hcl
triggers = {
  redeployment = sha1(jsonencode([
    # 기존 리소스들...
    aws_api_gateway_resource.users.id,          # 추가
    aws_api_gateway_method.users_get.id,        # 추가  
    aws_api_gateway_integration.users_get.id,   # 추가
  ]))
}
```

### 💼 API 버전 관리
```hcl
# v1 API
resource "aws_api_gateway_resource" "v1" {
  rest_api_id = aws_api_gateway_rest_api.main.id
  parent_id   = aws_api_gateway_rest_api.main.root_resource_id
  path_part   = "v1"
}

# v2 API  
resource "aws_api_gateway_resource" "v2" {
  rest_api_id = aws_api_gateway_rest_api.main.id
  parent_id   = aws_api_gateway_rest_api.main.root_resource_id
  path_part   = "v2"
}
```

### 💼 Rate Limiting 조정
```hcl
# 환경별 제한
throttle_settings {
  burst_limit = var.environment == "prod" ? 1000 : 200
  rate_limit  = var.environment == "prod" ? 500 : 100
}
```

---

## ❗ 주의사항

### ⚠️ Deployment 관련
```hcl
# ❌ 잘못된 설정: Trigger 누락
triggers = {}  # 변경사항이 반영되지 않음

# ✅ 올바른 설정: 모든 의존 리소스 포함
triggers = {
  redeployment = sha1(jsonencode([
    # 모든 resource, method, integration ID 포함
  ]))
}
```

### ⚠️ CORS 설정
```hcl
# ❌ 보안 위험: 너무 관대한 설정
"Access-Control-Allow-Origin" = "'*'"
"Access-Control-Allow-Headers" = "'*'"

# ✅ 보안 강화: 필요한 것만 허용
"Access-Control-Allow-Origin" = "'https://myapp.com'"
"Access-Control-Allow-Headers" = "'Content-Type,Authorization'"
```

### ⚠️ Lambda Integration
```hcl
# ❌ 주의: Lambda 호출은 항상 POST
integration_http_method = "GET"  # 작동하지 않음

# ✅ 올바른 설정
integration_http_method = "POST"  # Lambda는 항상 POST
```

---

## 💡 Pro Tips

### 🎯 성능 최적화
```hcl
# 1. 적절한 Throttling 설정
throttle_settings {
  burst_limit = 200   # 급증 트래픽 대응
  rate_limit  = 100   # 지속 가능한 처리량
}

# 2. X-Ray 활성화로 병목 지점 식별
xray_tracing_enabled = true
```

### 🎯 비용 최적화
```hcl
# 1. 필요한 로그만 수집
access_log_settings {
  format = jsonencode({
    requestId = "$context.requestId"
    status    = "$context.status"
    # 필요한 필드만 선택
  })
}

# 2. Request Validation으로 Lambda 호출 최소화
request_validator_id = aws_api_gateway_request_validator.main.id
```

### 🎯 보안 강화
```hcl
# 1. WAF 연동
resource "aws_wafv2_web_acl_association" "api_gateway" {
  resource_arn = aws_api_gateway_stage.main.arn
  web_acl_arn  = aws_wafv2_web_acl.api_gateway.arn
}

# 2. API Key 기반 제한 (선택사항)
resource "aws_api_gateway_usage_plan" "main" {
  name = "${local.project_name}-usage-plan"
  
  api_stages {
    api_id = aws_api_gateway_rest_api.main.id
    stage  = aws_api_gateway_stage.main.stage_name
  }
  
  throttle_settings {
    rate_limit  = 1000
    burst_limit = 2000
  }
}
```

---

**다음 파일**: [`08-cloudfront.md`](./08-cloudfront.md) - CDN 및 엣지 캐싱 완전 분석
