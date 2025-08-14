# 🌐 08. CloudFront - CDN 및 엣지 캐싱 완전 분석

> **파일 역할**: AWS CloudFront를 통한 글로벌 CDN 구성 및 보안 강화

## 🔍 파일 개요

`cloudfront.tf`는 우리 애플리케이션의 **글로벌 전송 계층**입니다. 전 세계 사용자에게 빠른 컨텐츠 전송을 제공하며, 다음을 담당합니다:

- **글로벌 CDN** - 전 세계 엣지 로케이션에서 캐싱
- **서명된 URL** - 보안이 강화된 파일 접근 제어
- **Lambda@Edge** - 엣지에서 실시간 권한 검증
- **OAC 보안** - S3 직접 접근 차단
- **다중 리전 DR** - 재해복구 지원

---

## 📚 라인바이라인 분석

### 🔧 Lines 1-8: Origin Access Control (OAC)
```hcl
# CloudFront Origin Access Control (OAC)
resource "aws_cloudfront_origin_access_control" "main" {
  name                              = "${local.project_name}-oac"
  description                       = "OAC for S3 bucket access"
  origin_access_control_origin_type = "s3"
  signing_behavior                  = "always"
  signing_protocol                  = "sigv4"
}
```

#### 🔍 OAC vs OAI 비교
**기존 방식 (OAI - Origin Access Identity)**:
```
문제점:
- 보안 취약점 존재
- SigV4 서명 미지원
- AWS 권장 사항에서 제외
```

**새로운 방식 (OAC - Origin Access Control)**:
```
장점:
- 강화된 보안
- SigV4 서명 지원
- AWS 최신 보안 표준
- 세밀한 권한 제어
```

#### 🔍 Line 6: `origin_access_control_origin_type = "s3"`
**지원되는 Origin 타입들**:
- `"s3"` - S3 버킷 (우리 사용)
- `"mediastore"` - AWS Elemental MediaStore
- `"mediapackage"` - AWS Elemental MediaPackage

#### 🔍 Lines 7-8: 서명 설정
```hcl
signing_behavior = "always"
signing_protocol = "sigv4"
```

**Signing Behavior 옵션**:
- `"always"` - 모든 요청에 서명 (최고 보안)
- `"never"` - 서명하지 않음 (공개 컨텐츠용)
- `"no-override"` - Origin 설정 따름

**SigV4 프로토콜**:
- AWS의 최신 서명 표준
- 요청 위조 방지
- 시간 기반 보안

---

### 🔧 Lines 10-18: CloudFront 공개 키
```hcl
# CloudFront Public Key for signed URLs
resource "aws_cloudfront_public_key" "main" {
  comment     = "${local.project_name} public key"
  encoded_key = file("${path.module}/cloudfront-keys/public_key.pem")
  name        = "${local.project_name}-public-key"
}

# CloudFront Key Group
resource "aws_cloudfront_key_group" "main" {
  name    = "${local.project_name}-key-group"
  comment = "Key group for signed URLs"
  items   = [aws_cloudfront_public_key.main.id]
}
```

#### 🔍 CloudFront 서명된 URL 시스템
**RSA 키 페어 기반 서명**:
```
1. RSA 키 페어 생성:
   - private_key.pem (서버에서 서명 생성)
   - public_key.pem (CloudFront에서 검증)

2. 서명된 URL 생성 과정:
   Lambda → Private Key로 서명 → 서명된 URL 생성

3. 서명 검증 과정:
   CloudFront → Public Key로 검증 → 유효시 파일 전송
```

#### 🔍 Line 13: `file("${path.module}/cloudfront-keys/public_key.pem")`
**파일 시스템 접근**:
- `file()` 함수로 로컬 파일 읽기
- `${path.module}` = 현재 Terraform 모듈 디렉토리
- 실제 경로: `./cloudfront-keys/public_key.pem`

**🔐 키 페어 생성 방법**:
```bash
# RSA 키 페어 생성
openssl genrsa -out private_key.pem 2048
openssl rsa -pubout -in private_key.pem -out public_key.pem

# 키 검증
openssl rsa -in private_key.pem -text -noout
openssl rsa -pubin -in public_key.pem -text -noout
```

#### 🔍 Key Group 개념
**Key Group vs Trusted Signers**:
```
Trusted Signers (기존 방식):
- AWS 계정 기반
- 복잡한 관리
- 유연성 제한

Key Group (권장 방식):
- 키 그룹 기반 관리
- 여러 키 지원
- 유연한 로테이션
```

---

### 🔧 Lines 20-70: CloudFront Distribution 메인 설정
```hcl
resource "aws_cloudfront_distribution" "main" {
  origin {
    domain_name              = aws_s3_bucket.primary_images.bucket_regional_domain_name
    origin_access_control_id = aws_cloudfront_origin_access_control.main.id
    origin_id                = "S3-${aws_s3_bucket.primary_images.bucket}"

    # Custom headers for additional security
    custom_header {
      name  = var.custom_header_name
      value = random_password.custom_header.result
    }
  }

  enabled         = true
  is_ipv6_enabled = true
  comment         = "${local.project_name} CloudFront Distribution"
```

#### 🔍 Origin 설정 분석
**`domain_name` 선택**:
```hcl
# 잘못된 선택
domain_name = aws_s3_bucket.primary_images.bucket_domain_name
# 결과: "bucket-name.s3.amazonaws.com" (Legacy)

# 올바른 선택 (우리가 사용)
domain_name = aws_s3_bucket.primary_images.bucket_regional_domain_name  
# 결과: "bucket-name.s3.us-east-1.amazonaws.com" (Regional)
```

**Regional Domain Name 장점**:
- 더 빠른 응답 속도
- 리전별 장애 대응
- 최신 S3 기능 지원

#### 🔍 Lines 25-28: Custom Header 보안
```hcl
custom_header {
  name  = var.custom_header_name    # "X-Custom-Auth-Header"
  value = random_password.custom_header.result  # 랜덤 생성된 값
}
```

**보안 메커니즘**:
```
CloudFront → S3 요청시:
Header: X-Custom-Auth-Header: abc123def456

S3 → API Gateway 요청시:  
Header: X-Custom-Auth-Header: abc123def456

API Gateway WAF:
- 헤더 값이 abc123def456인가? → 통과
- 헤더가 없거나 다른 값? → 차단
```

**🔐 보안 효과**:
- 외부에서 API Gateway 직접 호출 불가
- CloudFront를 거친 요청만 허용
- DDoS 공격 1차 방어

#### 🔍 Lines 30-32: IPv6 및 기본 설정
```hcl
enabled         = true
is_ipv6_enabled = true
comment         = "${local.project_name} CloudFront Distribution"
```

**IPv6 활성화 이유**:
- 글로벌 사용자 지원 확대
- 미래 대비 (IPv4 주소 고갈)
- 일부 지역에서 더 빠른 연결

---

### 🔧 Lines 35-65: Default Cache Behavior
```hcl
default_cache_behavior {
  allowed_methods  = ["DELETE", "GET", "HEAD", "OPTIONS", "PATCH", "POST", "PUT"]
  cached_methods   = ["GET", "HEAD"]
  target_origin_id = "S3-${aws_s3_bucket.primary_images.bucket}"

  forwarded_values {
    query_string = false
    cookies {
      forward = "none"
    }
  }

  # Lambda@Edge function association
  lambda_function_association {
    event_type   = "viewer-request"
    lambda_arn   = aws_lambda_function.edge_auth.qualified_arn
    include_body = false
  }

  viewer_protocol_policy = "redirect-to-https"
  min_ttl                = 0
  default_ttl            = 3600
  max_ttl                = 86400
  compress               = true

  # Trusted key groups for signed URLs
  trusted_key_groups = [aws_cloudfront_key_group.main.id]
}
```

#### 🔍 HTTP Methods 정책
```hcl
allowed_methods = ["DELETE", "GET", "HEAD", "OPTIONS", "PATCH", "POST", "PUT"]
cached_methods  = ["GET", "HEAD"]
```

**Method 분류**:
```
Read-Only (캐시 가능):
- GET, HEAD → 캐시됨

Write Operations (캐시 불가):
- POST, PUT, DELETE, PATCH → 항상 Origin으로 전달

Utility:
- OPTIONS → CORS preflight 용도
```

#### 🔍 Forwarded Values 설정
```hcl
forwarded_values {
  query_string = false  # Query parameter 무시
  cookies {
    forward = "none"    # Cookie 전달 안 함
  }
}
```

**캐시 효율성 최적화**:
```
query_string = false:
- /image.jpg?v=1 → /image.jpg로 정규화
- 동일한 파일의 다양한 Query로 인한 캐시 미스 방지

cookies forward = "none":
- 사용자별 Cookie로 인한 캐시 파편화 방지
- 정적 파일은 모든 사용자에게 동일하므로 Cookie 불필요
```

#### 🔍 Lines 47-51: Lambda@Edge 연결
```hcl
lambda_function_association {
  event_type   = "viewer-request"
  lambda_arn   = aws_lambda_function.edge_auth.qualified_arn
  include_body = false
}
```

**Lambda@Edge 이벤트 타입들**:
```
1. viewer-request (우리 사용):
   Client → CloudFront → Lambda@Edge → Origin
   ↑ 여기서 실행

2. origin-request:
   Client → CloudFront → Lambda@Edge → Origin
                          ↑ 여기서 실행

3. origin-response:
   Client ← CloudFront ← Lambda@Edge ← Origin
                          ↑ 여기서 실행

4. viewer-response:
   Client ← CloudFront ← Lambda@Edge ← Origin
          ↑ 여기서 실행
```

**viewer-request 선택 이유**:
- 가장 빠른 차단 (권한 없으면 Origin까지 가지 않음)
- 캐시 이전에 실행 (보안 검증 우선)
- 지연시간 최소화

#### 🔍 Lines 53-56: TTL 설정
```hcl
min_ttl     = 0      # 최소 캐시 시간
default_ttl = 3600   # 기본 캐시 시간 (1시간)
max_ttl     = 86400  # 최대 캐시 시간 (24시간)
```

**TTL (Time To Live) 전략**:
```
Static Images (우리 상황):
- min_ttl = 0: Cache-Control 헤더 존중
- default_ttl = 3600: 1시간 캐시 (적당한 균형)
- max_ttl = 86400: 최대 24시간 (메모리 효율)

Dynamic Content라면:
- min_ttl = 0, default_ttl = 0, max_ttl = 0 (캐시 안 함)
```

#### 🔍 Line 58: `trusted_key_groups = [aws_cloudfront_key_group.main.id]`
**서명된 URL 활성화**:
```
이 설정이 있으면:
- 서명된 URL만 접근 가능
- 일반 URL은 403 Forbidden

이 설정이 없으면:
- 모든 URL 접근 가능 (Public)
- 보안 취약
```

---

### 🔧 Lines 67-75: Price Class 및 지역 제한
```hcl
# Price class
price_class = var.cloudfront_price_class

# Geographic restrictions
restrictions {
  geo_restriction {
    restriction_type = "none"
  }
}
```

#### 🔍 CloudFront Price Class
**`var.cloudfront_price_class` 옵션들**:

**PriceClass_All (가장 비쌈)**:
```
전 세계 모든 엣지 로케이션:
- 북미, 유럽, 아시아, 오세아니아, 남미, 아프리카
- 최고의 글로벌 성능
- 가장 높은 비용
```

**PriceClass_200 (중간)**:
```
주요 지역 엣지 로케이션:
- 북미, 유럽, 아시아, 인도
- 대부분의 사용자에게 좋은 성능
- 합리적인 비용
```

**PriceClass_100 (가장 저렴, 우리 기본값)**:
```
핵심 지역만:
- 북미, 유럽
- 기본적인 글로벌 커버리지
- 최저 비용
```

**실제 선택 가이드**:
```hcl
# 글로벌 서비스
price_class = "PriceClass_All"

# 주요 시장 대상
price_class = "PriceClass_200"  

# 비용 최적화 (우리 선택)
price_class = "PriceClass_100"
```

#### 🔍 Geographic Restrictions
```hcl
restrictions {
  geo_restriction {
    restriction_type = "none"  # 제한 없음
  }
}
```

**다른 제한 옵션들**:
```hcl
# 특정 국가만 허용
geo_restriction {
  restriction_type   = "whitelist"
  locations          = ["US", "KR", "JP"]
}

# 특정 국가 차단
geo_restriction {
  restriction_type   = "blacklist"  
  locations          = ["CN", "RU"]
}
```

---

### 🔧 Lines 77-80: SSL 인증서
```hcl
# SSL certificate
viewer_certificate {
  cloudfront_default_certificate = true
}
```

#### 🔍 SSL 인증서 옵션들
**CloudFront 기본 인증서 (우리 사용)**:
```
장점:
- 무료
- 자동 관리
- 즉시 사용 가능

단점:
- *.cloudfront.net 도메인만 지원
- 커스텀 도메인 불가
```

**커스텀 도메인 사용시**:
```hcl
viewer_certificate {
  acm_certificate_arn      = aws_acm_certificate.main.arn
  ssl_support_method       = "sni-only"
  minimum_protocol_version = "TLSv1.2_2021"
}
```

---

### 🔧 Lines 82-87: CloudFront 로깅
```hcl
# Logging configuration
logging_config {
  include_cookies = false
  bucket          = aws_s3_bucket.cloudfront_logs.bucket_domain_name
  prefix          = "cloudfront-logs/"
}
```

#### 🔍 CloudFront 로그 분석
**로그에 포함되는 정보**:
```
# 로그 파일 예시 (Tab 구분)
2023-08-14  10:30:00  LAX3  1024  203.0.113.1  GET  d123.cloudfront.net  /image.jpg  200  https://example.com/  Mozilla/5.0...  -  RefreshHit  abc123def456
```

**필드 설명**:
- **LAX3**: 엣지 로케이션 (Los Angeles)
- **1024**: 응답 크기 (bytes)
- **203.0.113.1**: 클라이언트 IP
- **RefreshHit**: 캐시 상태

**로그 활용 사례**:
```bash
# 가장 많이 요청된 파일
awk '{print $8}' cloudfront.log | sort | uniq -c | sort -nr

# 지역별 트래픽 분석
awk '{print $3}' cloudfront.log | sort | uniq -c

# 캐시 히트율 계산
awk '{print $14}' cloudfront.log | grep -c "Hit" / total_requests * 100
```

---

### 🔧 Lines 89-91: WAF 연결
```hcl
# Web Application Firewall
web_acl_id = aws_wafv2_web_acl.main.arn
```

#### 🔍 CloudFront + WAF 조합
**보안 계층 구조**:
```
1. CloudFront WAF (엣지에서 차단)
   - 지역 차단
   - Rate limiting
   - SQL injection 방어

2. Custom Header 검증 (CloudFront → API Gateway)
   - 직접 API 호출 차단

3. API Gateway WAF (API 레벨 차단)
   - 세밀한 요청 검증
   - 비즈니스 로직 보호

4. Cognito 인증 (사용자 레벨 차단)
   - 인증된 사용자만 허용
```

---

### 🔧 Lines 100-120: S3 버킷 정책 업데이트
```hcl
# Update S3 bucket policy to allow CloudFront OAC access
resource "aws_s3_bucket_policy" "primary_images" {
  bucket = aws_s3_bucket.primary_images.id

  policy = jsonencode({
    Version = "2012-10-17"
    Statement = [
      {
        Sid    = "AllowCloudFrontServicePrincipal"
        Effect = "Allow"
        Principal = {
          Service = "cloudfront.amazonaws.com"
        }
        Action   = "s3:GetObject"
        Resource = "${aws_s3_bucket.primary_images.arn}/*"
        Condition = {
          StringEquals = {
            "AWS:SourceArn" = aws_cloudfront_distribution.main.arn
          }
        }
      }
    ]
  })
}
```

#### 🔍 OAC 권한 모델
**이전 방식 (OAI)**:
```json
{
  "Principal": {
    "AWS": "arn:aws:iam::cloudfront:user/CloudFront-Origin-Access-Identity-ABCDEFG1234567"
  }
}
```

**새로운 방식 (OAC)**:
```json
{
  "Principal": {
    "Service": "cloudfront.amazonaws.com"
  },
  "Condition": {
    "StringEquals": {
      "AWS:SourceArn": "arn:aws:cloudfront::123456789012:distribution/ABCDEFG1234567"
    }
  }
}
```

**보안 강화 효과**:
- 특정 CloudFront Distribution만 접근 허용
- 다른 AWS 계정의 CloudFront는 차단
- 서비스 주체 기반 더 안전한 인증

---

### 🔧 Lines 140-170: CloudWatch 알람
```hcl
# CloudWatch alarms for CloudFront
resource "aws_cloudwatch_metric_alarm" "cloudfront_4xx_errors" {
  alarm_name          = "${local.project_name}-cloudfront-4xx-errors"
  comparison_operator = "GreaterThanThreshold"
  evaluation_periods  = "2"
  metric_name         = "4xxErrorRate"
  namespace           = "AWS/CloudFront"
  period              = "300"
  statistic           = "Average"
  threshold           = "5"
  alarm_description   = "CloudFront 4xx error rate is high"
  alarm_actions       = [aws_sns_topic.alerts.arn]

  dimensions = {
    DistributionId = aws_cloudfront_distribution.main.id
  }

  tags = local.common_tags
}
```

#### 🔍 CloudFront 메트릭 분석
**4xx vs 5xx 에러**:
```
4xx 에러 (클라이언트 문제):
- 401 Unauthorized: 인증 실패
- 403 Forbidden: 권한 없음 (서명된 URL 만료)
- 404 Not Found: 파일 없음

5xx 에러 (서버 문제):
- 500 Internal Server Error: Origin 서버 오류
- 502 Bad Gateway: Origin 연결 실패
- 503 Service Unavailable: Origin 과부하
```

**임계값 설정 근거**:
```
4xx 임계값 = 5%:
- 일반적인 404 에러는 정상 범위
- 5% 초과시 비정상적 패턴 (공격 등)

5xx 임계값 = 1%:
- 서버 에러는 즉시 대응 필요
- 1% 초과시 심각한 문제
```

---

### 🔧 Lines 180-230: Secondary Region Distribution
```hcl
# Secondary CloudFront Distribution for DR
resource "aws_cloudfront_distribution" "secondary" {
  provider = aws.secondary

  origin {
    domain_name              = aws_s3_bucket.secondary_images.bucket_regional_domain_name
    origin_access_control_id = aws_cloudfront_origin_access_control.secondary.id
    origin_id                = "S3-${aws_s3_bucket.secondary_images.bucket}"

    custom_header {
      name  = var.custom_header_name
      value = random_password.custom_header.result
    }
  }
  
  # ... 동일한 설정들
}
```

#### 🔍 다중 리전 DR 전략
**Primary vs Secondary Distribution**:
```
Primary Distribution (us-east-1):
- 메인 S3 버킷 연결
- 주 트래픽 처리
- Route53 Primary 레코드

Secondary Distribution (us-west-2):
- 백업 S3 버킷 연결 (CRR로 동기화)
- 장애시 자동 전환
- Route53 Secondary 레코드
```

**Route53 Failover 동작**:
```
정상 상황:
Client → Route53 → Primary CloudFront → us-east-1 S3

Primary 장애시:
Client → Route53 → Secondary CloudFront → us-west-2 S3
```

**동기화 메커니즘**:
```
1. 파일 업로드 → us-east-1 S3
2. S3 CRR → us-west-2 S3로 자동 복제
3. 두 CloudFront 모두 동일한 파일 서비스
```

---

## 🤔 설계 결정 분석

### 💡 아키텍처 선택 이유

#### 1. **서명된 URL + Lambda@Edge**
```
단순 CloudFront 대신 복잡한 구성을 선택한 이유:

보안 요구사항:
- 사용자별 파일 접근 제어
- 파일 다운로드 권한 검증
- 외부 직접 접근 차단

성능 요구사항:
- 전 세계 빠른 응답
- 엣지에서 권한 검증
- 캐시 효율성 최대화
```

#### 2. **OAC vs OAI**
```
최신 보안 표준 적용:
- AWS 권장 사항 준수
- 향후 지원 보장
- 강화된 보안 모델
```

#### 3. **Price Class 100**
```
비용 vs 성능 균형:
- 핵심 지역 커버리지
- 80% 사용자에게 좋은 성능
- 50% 비용 절약
```

---

## ⚡ 실제 동작 시나리오

### 🚀 서명된 URL 생성 및 사용
```
1. 클라이언트: GET /api/images/123/download
   → Lambda에서 권한 확인
   → CloudFront 서명된 URL 생성

2. 응답: 
   {
     "download_url": "https://d123.cloudfront.net/user-alice/image.jpg?Expires=1692021600&Signature=abc123&Key-Pair-Id=xyz789"
   }

3. 클라이언트: GET https://d123.cloudfront.net/user-alice/image.jpg?Expires=...
   → CloudFront에서 서명 검증
   → Lambda@Edge에서 권한 재확인
   → S3에서 파일 가져와서 전송
```

### 🚀 캐시 동작
```
첫 번째 요청:
CloudFront → Cache Miss → Lambda@Edge → S3 → 파일 전송 → 캐시 저장

두 번째 요청 (1시간 내):
CloudFront → Cache Hit → 즉시 파일 전송 (S3 접근 없음)

세 번째 요청 (1시간 후):
CloudFront → Cache Expired → Lambda@Edge → S3 → 파일 전송 → 캐시 갱신
```

### 🚀 DR 시나리오
```
Primary 리전 정상:
Client → Route53 → Primary CloudFront → us-east-1 S3

Primary 리전 장애:
1. Route53 Health Check 실패 감지
2. Route53이 Secondary CloudFront로 트래픽 전환
3. Client → Route53 → Secondary CloudFront → us-west-2 S3
4. 서비스 계속 제공 (사용자는 장애 인지 못함)
```

---

## 🔧 커스터마이징 가이드

### 💼 캐시 정책 조정
```hcl
# 이미지는 길게, API는 짧게
default_cache_behavior {
  # 정적 이미지용
  min_ttl     = 3600   # 1시간
  default_ttl = 86400  # 1일
  max_ttl     = 604800 # 1주일
}

# API 응답용 추가 behavior
ordered_cache_behavior {
  path_pattern     = "/api/*"
  target_origin_id = "API-Gateway"
  
  min_ttl     = 0
  default_ttl = 0  # 캐시 안 함
  max_ttl     = 0
}
```

### 💼 지역별 성능 최적화
```hcl
# 아시아 사용자 많은 경우
price_class = "PriceClass_200"

# 전 세계 사용자 대상
price_class = "PriceClass_All"

# 비용 최우선
price_class = "PriceClass_100"
```

### 💼 보안 강화
```hcl
# 커스텀 도메인 + SSL
viewer_certificate {
  acm_certificate_arn      = aws_acm_certificate.main.arn
  ssl_support_method       = "sni-only"
  minimum_protocol_version = "TLSv1.2_2021"
}

# 지역 제한 추가
restrictions {
  geo_restriction {
    restriction_type = "blacklist"
    locations        = ["CN", "RU", "KP"]
  }
}
```

---

## ❗ 주의사항

### ⚠️ Lambda@Edge 제약사항
```
실행 시간 제한:
- viewer-request: 5초
- origin-request: 30초

메모리 제한:
- viewer-request: 128MB
- origin-request: 변경 가능

리전 제한:
- 반드시 us-east-1에서 생성
- 전 세계 엣지로 자동 복제
```

### ⚠️ 서명된 URL 보안
```hcl
# ❌ 너무 긴 만료시간
expires = time() + (7 * 24 * 3600)  # 7일

# ✅ 적절한 만료시간
expires = time() + 3600  # 1시간
```

### ⚠️ 비용 관리
```hcl
# ❌ 비용 폭탄: 모든 지역
price_class = "PriceClass_All"

# ✅ 비용 효율: 필요한 지역만
price_class = "PriceClass_100"  # 또는 200
```

---

## 💡 Pro Tips

### 🎯 성능 최적화
```hcl
# 1. 압축 활성화
compress = true

# 2. HTTP/2 지원 (자동)
# CloudFront는 기본적으로 HTTP/2 지원

# 3. 적절한 TTL 설정
default_ttl = 3600  # 1시간 (이미지에 적합)
```

### 🎯 모니터링 강화
```bash
# CloudWatch Insights로 로그 분석
aws logs start-query \
  --log-group-name "/aws/cloudfront/distribution/E123456789" \
  --start-time 1691942400 \
  --end-time 1691946000 \
  --query-string 'fields @timestamp, status, uri | filter status >= 400'
```

### 🎯 캐시 효율성 측정
```bash
# 캐시 히트율 확인
aws cloudwatch get-metric-statistics \
  --namespace AWS/CloudFront \
  --metric-name CacheHitRate \
  --dimensions Name=DistributionId,Value=E123456789 \
  --start-time 2023-08-14T00:00:00Z \
  --end-time 2023-08-14T23:59:59Z \
  --period 3600 \
  --statistics Average
```

---

**다음 파일**: [`10-s3.md`](./10-s3.md) - S3 스토리지 완전 분석
