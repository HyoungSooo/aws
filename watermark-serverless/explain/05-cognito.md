# 🔐 05. Cognito Authentication - 사용자 인증과 권한 관리 완전 분석

> **파일 역할**: 사용자 인증, 권한 부여, 소셜 로그인 통합을 제공하는 완전한 인증 시스템 구성

## 🔍 파일 개요

`cognito.tf`는 프로젝트의 **identity backbone**입니다. 다음과 같은 핵심 기능을 제공합니다:

- **User Pool** - 사용자 등록, 로그인, 프로필 관리
- **Identity Pool** - AWS 리소스 직접 접근 권한 부여
- **Social Login** - Google, Facebook 등 소셜 로그인 통합
- **Hosted UI** - 완전한 로그인/회원가입 UI 제공
- **Fine-grained Access Control** - 사용자별 세밀한 권한 제어

---

## 📚 라인바이라인 분석

### 🔧 Lines 1-35: User Pool 핵심 설정
```hcl
# Cognito configuration

resource "aws_cognito_user_pool" "main" {
  name = "${local.project_name}-user-pool"

  # User attributes
  username_attributes      = ["email"]
  auto_verified_attributes = ["email"]
  
  # Password policy
  password_policy {
    minimum_length                   = 8
    require_lowercase               = true
    require_numbers                 = true
    require_symbols                 = true
    require_uppercase               = true
    temporary_password_validity_days = 7
  }

  # Account recovery
  account_recovery_setting {
    recovery_mechanism {
      name     = "verified_email"
      priority = 1
    }
  }

  # Email configuration
  email_configuration {
    email_sending_account = "COGNITO_DEFAULT"
  }

  tags = local.common_tags
}
```

#### 🔍 Username vs Email 전략
**`username_attributes = ["email"]`**:
```
기본 설정 (username):
- 사용자가 별도 username 생성
- 이메일과 username 모두 관리 필요
- 사용자 혼란 가능성

선택한 설정 (email as username):
- 이메일이 곧 사용자명
- 기억하기 쉬움
- 중복 검증 자동화
- 현대적 UX 패턴
```

**`auto_verified_attributes = ["email"]`**:
```
이메일 자동 검증 프로세스:
1. 사용자 회원가입 시 이메일 입력
2. Cognito가 자동으로 검증 이메일 발송
3. 사용자가 이메일 내 링크 클릭
4. 계정 활성화 완료

장점:
- 유효한 이메일 주소 보장
- 스팸 계정 방지
- 비밀번호 재설정 경로 확보
```

#### 🔍 강력한 비밀번호 정책
**보안 강도 분석**:
```
최소 8자 + 4가지 문자 유형:
- 소문자 (a-z)
- 대문자 (A-Z)  
- 숫자 (0-9)
- 특수문자 (!@#$%^&*)

보안 강도:
- 가능한 조합: 약 6.6×10^15
- 브루트포스 공격 저항성: 높음
- OWASP 권장사항 준수

사용자 경험:
- 임시 비밀번호 7일 유효
- 충분한 변경 시간 제공
```

#### 🔍 계정 복구 메커니즘
**`account_recovery_setting`**:
```
복구 방법 우선순위:
1. verified_email (priority: 1)
   - 검증된 이메일로 재설정 링크 발송
   - 가장 안전하고 일반적인 방법

추가 가능한 방법들:
2. verified_phone_number
   - SMS로 재설정 코드 발송
   - 추가 비용 발생

3. admin_only
   - 관리자만 비밀번호 재설정 가능
   - 엔터프라이즈 환경에서 사용
```

---

### 🔧 Lines 37-70: User Pool Client 설정
```hcl
resource "aws_cognito_user_pool_client" "main" {
  name         = "${local.project_name}-client"
  user_pool_id = aws_cognito_user_pool.main.id

  # OAuth settings
  allowed_oauth_flows          = ["code"]
  allowed_oauth_scopes         = ["openid", "email", "profile"]
  allowed_oauth_flows_user_pool_client = true
  
  # Callback URLs
  callback_urls = var.allowed_origins
  logout_urls   = var.allowed_origins

  # Token settings
  access_token_validity  = 1   # 1 hour
  id_token_validity     = 1   # 1 hour  
  refresh_token_validity = 30  # 30 days

  # Security settings
  generate_secret                      = false
  prevent_user_existence_errors       = "ENABLED"
  enable_token_revocation             = true
  
  # Supported identity providers
  supported_identity_providers = ["COGNITO"]

  depends_on = [
    aws_cognito_user_pool.main
  ]
}
```

#### 🔍 OAuth 2.0 Flow 설정
**`allowed_oauth_flows = ["code"]`**:
```
Authorization Code Flow (선택됨):
1. 클라이언트가 사용자를 Cognito로 리다이렉트
2. 사용자 로그인 완료
3. Cognito가 authorization code 반환
4. 클라이언트가 code를 token으로 교환
5. Access token, ID token, Refresh token 수령

보안 장점:
- 토큰이 브라우저 URL에 노출되지 않음
- PKCE 지원으로 추가 보안
- Refresh token으로 장기 세션 관리
```

**OAuth Scopes 분석**:
```
openid:
- OpenID Connect 표준 식별자
- ID token 발급에 필수
- 사용자 고유 식별자 제공

email:
- 사용자 이메일 주소 접근 권한
- 프로필 정보 표시에 사용
- 알림 발송 권한

profile:
- 기본 프로필 정보 (이름, 프로필 사진 등)
- 사용자 경험 개인화
- 소셜 기능 구현시 활용
```

#### 🔍 토큰 유효기간 전략
**짧은 Access Token (1시간)**:
```
보안 목적:
- 토큰 탈취시 피해 최소화
- 정기적인 권한 재검증
- 세션 하이재킹 방지

사용자 경험:
- 1시간마다 자동 갱신
- Refresh token으로 seamless 갱신
- 사용자는 재로그인 필요없음
```

**긴 Refresh Token (30일)**:
```
편의성:
- 한 달간 자동 로그인 유지
- 모바일 앱에서 특히 중요
- 사용자 이탈 방지

보안 고려사항:
- 토큰 회전(rotation) 정책 적용
- 의심스러운 활동시 즉시 무효화
- 디바이스별 토큰 관리
```

#### 🔍 `generate_secret = false`
**Public Client vs Confidential Client**:
```
Public Client (generate_secret = false):
- 클라이언트 시크릿 없음
- SPA, 모바일 앱에 적합
- 시크릿을 안전하게 저장할 수 없는 환경

Confidential Client (generate_secret = true):
- 클라이언트 시크릿 보유
- 서버 사이드 애플리케이션에 적합
- 추가 보안 계층 제공

우리 선택 이유:
- React SPA에서 시크릿 저장 불가
- PKCE로 추가 보안 확보
```

---

### 🔧 Lines 72-90: User Pool Domain
```hcl
resource "aws_cognito_user_pool_domain" "main" {
  domain       = "${var.cognito_domain_prefix}-${var.environment}-${random_string.bucket_suffix.result}"
  user_pool_id = aws_cognito_user_pool.main.id
}
```

#### 🔍 Hosted UI Domain 전략
**동적 도메인 생성**:
```
Template: ${prefix}-${env}-${random}
Example: watermark-auth-dev-a1b2c3d4

최종 도메인:
watermark-auth-dev-a1b2c3d4.auth.us-east-1.amazoncognito.com

장점:
- 환경별 독립적인 도메인
- 글로벌 유니크 보장
- 충돌 방지
```

**Hosted UI 기능**:
```
제공되는 페이지:
- /login: 로그인 페이지
- /signup: 회원가입 페이지  
- /forgotPassword: 비밀번호 재설정
- /confirmPassword: 비밀번호 확인
- /mfa: 다중 인증 페이지

커스터마이징:
- CSS 스타일 수정 가능
- 로고 및 브랜딩 적용
- 다국어 지원
```

---

### 🔧 Lines 92-130: Identity Pool 설정
```hcl
resource "aws_cognito_identity_pool" "main" {
  identity_pool_name               = "${local.project_name}-identity-pool"
  allow_unauthenticated_identities = false

  cognito_identity_providers {
    client_id               = aws_cognito_user_pool_client.main.id
    provider_name          = aws_cognito_user_pool.main.endpoint
    server_side_token_check = false
  }

  tags = local.common_tags
}

resource "aws_cognito_identity_pool_roles_attachment" "main" {
  identity_pool_id = aws_cognito_identity_pool.main.id

  roles = {
    authenticated = aws_iam_role.cognito_authenticated.arn
  }

  role_mapping {
    identity_provider         = aws_cognito_user_pool.main.endpoint
    ambiguous_role_resolution = "AuthenticatedRole"
    type                     = "Rules"

    mapping_rule {
      claim      = "cognito:groups"
      match_type = "Equals"
      value      = "admin"
      role_arn   = aws_iam_role.cognito_admin.arn
    }

    mapping_rule {
      claim      = "cognito:groups"
      match_type = "Equals"  
      value      = "user"
      role_arn   = aws_iam_role.cognito_authenticated.arn
    }
  }
}
```

#### 🔍 Identity Pool vs User Pool
**User Pool (인증)**:
```
목적: 사용자가 누구인지 확인
기능:
- 로그인/회원가입
- 비밀번호 관리
- 사용자 프로필
- JWT 토큰 발급

결과: JWT 토큰 (사용자 신원 증명)
```

**Identity Pool (권한부여)**:
```
목적: AWS 리소스 접근 권한 부여
기능:
- JWT 토큰을 AWS 자격증명으로 교환
- 임시 AWS 자격증명 발급
- IAM 역할 매핑

결과: AWS Access Key, Secret Key, Session Token
```

#### 🔍 `allow_unauthenticated_identities = false`
**인증된 사용자만 허용**:
```
false (선택된 설정):
- 로그인한 사용자만 AWS 리소스 접근
- 보안성 최대화
- 사용자 추적 가능

true (게스트 접근 허용):
- 익명 사용자도 제한적 접근 가능
- 퍼블릭 콘텐츠 서비스에 적합
- 보안 리스크 증가

우리 선택 이유:
- 개인 이미지 파일 보호
- 무분별한 리소스 사용 방지
```

#### 🔍 Role Mapping 전략
**그룹 기반 권한 분리**:
```
admin 그룹:
- 모든 S3 버킷 접근
- CloudWatch 로그 조회
- 시스템 관리 권한

user 그룹:
- 자신의 폴더만 접근
- 제한적 S3 권한
- 기본 사용자 기능

매핑 로직:
JWT 토큰의 cognito:groups 클레임 확인
→ 그룹에 따라 IAM 역할 할당
→ 해당 역할의 권한으로 AWS 접근
```

---

### 🔧 Lines 132-180: IAM 역할 정의
```hcl
# IAM roles for Cognito Identity Pool
resource "aws_iam_role" "cognito_authenticated" {
  name = "${local.project_name}-cognito-authenticated"

  assume_role_policy = jsonencode({
    Version = "2012-10-17"
    Statement = [
      {
        Effect = "Allow"
        Principal = {
          Federated = "cognito-identity.amazonaws.com"
        }
        Action = "sts:AssumeRoleWithWebIdentity"
        Condition = {
          StringEquals = {
            "cognito-identity.amazonaws.com:aud" = aws_cognito_identity_pool.main.id
          }
        }
      }
    ]
  })

  tags = local.common_tags
}

resource "aws_iam_role" "cognito_admin" {
  name = "${local.project_name}-cognito-admin"

  assume_role_policy = jsonencode({
    Version = "2012-10-17"
    Statement = [
      {
        Effect = "Allow"
        Principal = {
          Federated = "cognito-identity.amazonaws.com"
        }
        Action = "sts:AssumeRoleWithWebIdentity"
        Condition = {
          StringEquals = {
            "cognito-identity.amazonaws.com:aud" = aws_cognito_identity_pool.main.id
          }
        }
      }
    ]
  })

  tags = local.common_tags
}
```

#### 🔍 Web Identity Federation
**`sts:AssumeRoleWithWebIdentity`**:
```
동작 과정:
1. 사용자가 Cognito에서 JWT 토큰 획득
2. 클라이언트가 해당 토큰으로 STS 호출
3. STS가 JWT 검증 후 임시 AWS 자격증명 발급
4. 클라이언트가 AWS 서비스에 해당 자격증명으로 접근

보안 메커니즘:
- 토큰의 audience(aud) 클레임 검증
- 특정 Identity Pool만 신뢰
- 임시 자격증명 (15분-1시간 유효)
```

**Condition 검증**:
```json
"Condition": {
  "StringEquals": {
    "cognito-identity.amazonaws.com:aud": "us-east-1:12345678-1234-1234-1234-123456789012"
  }
}
```
```
보안 효과:
- 특정 Identity Pool에서 발급된 토큰만 허용
- 다른 Cognito Pool의 토큰으로는 접근 불가
- Cross-account 공격 방지
```

---

### 🔧 Lines 182-230: IAM 정책 연결
```hcl
resource "aws_iam_role_policy" "cognito_authenticated_policy" {
  name = "${local.project_name}-cognito-authenticated-policy"
  role = aws_iam_role.cognito_authenticated.id

  policy = jsonencode({
    Version = "2012-10-17"
    Statement = [
      {
        Effect = "Allow"
        Action = [
          "s3:GetObject",
          "s3:PutObject",
          "s3:DeleteObject"
        ]
        Resource = [
          "${aws_s3_bucket.main.arn}/users/$${cognito-identity.amazonaws.com:sub}/*"
        ]
      },
      {
        Effect = "Allow"
        Action = [
          "s3:ListBucket"
        ]
        Resource = aws_s3_bucket.main.arn
        Condition = {
          StringLike = {
            "s3:prefix" = ["users/$${cognito-identity.amazonaws.com:sub}/*"]
          }
        }
      }
    ]
  })
}

resource "aws_iam_role_policy" "cognito_admin_policy" {
  name = "${local.project_name}-cognito-admin-policy"
  role = aws_iam_role.cognito_admin.id

  policy = jsonencode({
    Version = "2012-10-17"
    Statement = [
      {
        Effect = "Allow"
        Action = [
          "s3:*"
        ]
        Resource = [
          aws_s3_bucket.main.arn,
          "${aws_s3_bucket.main.arn}/*"
        ]
      },
      {
        Effect = "Allow"
        Action = [
          "logs:CreateLogGroup",
          "logs:CreateLogStream", 
          "logs:PutLogEvents",
          "logs:DescribeLogGroups",
          "logs:DescribeLogStreams"
        ]
        Resource = "*"
      }
    ]
  })
}
```

#### 🔍 사용자별 폴더 격리
**`${cognito-identity.amazonaws.com:sub}`**:
```
동적 정책 변수:
- sub: Cognito Identity Pool의 고유 사용자 ID
- 각 사용자마다 다른 값
- 변경 불가능한 영구 식별자

실제 경로 예시:
사용자 A: s3://bucket/users/us-east-1:12345678-1234-1234-1234-123456789012/*
사용자 B: s3://bucket/users/us-east-1:87654321-4321-4321-4321-210987654321/*

격리 효과:
- 사용자 A는 사용자 B의 파일에 접근 불가
- 각자의 폴더에만 읽기/쓰기 권한
- Zero-trust 보안 모델 구현
```

#### 🔍 ListBucket 권한과 Prefix 제한
**조건부 ListBucket**:
```json
{
  "Action": "s3:ListBucket",
  "Resource": "arn:aws:s3:::bucket",
  "Condition": {
    "StringLike": {
      "s3:prefix": ["users/${cognito-identity.amazonaws.com:sub}/*"]
    }
  }
}
```

```
필요 이유:
- S3 콘솔에서 폴더 구조 표시
- 클라이언트에서 파일 목록 조회
- 파일 존재 여부 확인

보안 제한:
- 자신의 prefix에 해당하는 객체만 목록 조회
- 다른 사용자의 파일명도 볼 수 없음
- 버킷 루트 레벨 목록 조회 불가
```

#### 🔍 관리자 vs 일반 사용자 권한
**일반 사용자 (최소 권한)**:
```
S3 권한:
- 자신의 폴더에만 GetObject, PutObject, DeleteObject
- 조건부 ListBucket

제한사항:
- 버킷 설정 변경 불가
- 다른 사용자 영역 접근 불가
- 버킷 정책 수정 불가
```

**관리자 (전체 권한)**:
```
S3 권한:
- 버킷 전체에 대한 s3:* 권한
- 모든 사용자 파일 접근 가능
- 버킷 설정 및 정책 관리

CloudWatch 권한:
- 로그 조회 및 분석
- 시스템 모니터링
- 디버깅 및 트러블슈팅
```

---

### 🔧 Lines 232-270: 소셜 로그인 설정 (조건부)
```hcl
# Google Identity Provider (conditional)
resource "aws_cognito_identity_provider" "google" {
  count = var.google_client_id != "" ? 1 : 0

  user_pool_id  = aws_cognito_user_pool.main.id
  provider_name = "Google"
  provider_type = "Google"

  provider_details = {
    client_id     = var.google_client_id
    client_secret = var.google_client_secret
    authorize_scopes = "openid email profile"
  }

  attribute_mapping = {
    email    = "email"
    username = "sub"
    name     = "name"
  }
}

# Facebook Identity Provider (conditional)
resource "aws_cognito_identity_provider" "facebook" {
  count = var.facebook_app_id != "" ? 1 : 0

  user_pool_id  = aws_cognito_user_pool.main.id
  provider_name = "Facebook"
  provider_type = "Facebook"

  provider_details = {
    client_id     = var.facebook_app_id
    client_secret = var.facebook_app_secret
    authorize_scopes = "public_profile,email"
  }

  attribute_mapping = {
    email    = "email"
    username = "id"
    name     = "name"
  }
}
```

#### 🔍 조건부 소셜 로그인
**`count = var.google_client_id != "" ? 1 : 0`**:
```
유연한 배포 전략:
- OAuth 설정이 있으면 소셜 로그인 활성화
- 설정이 없으면 소셜 로그인 비활성화
- 환경별로 다른 소셜 로그인 설정 가능

개발 환경:
- 소셜 로그인 설정 생략 가능
- 이메일/비밀번호 로그인만 사용
- 빠른 테스트 가능

운영 환경:
- 전체 소셜 로그인 활성화
- 사용자 편의성 극대화
```

#### 🔍 Attribute Mapping 전략
**Google 매핑**:
```
Google 토큰 → Cognito 속성
email → email: 이메일 주소 동기화
sub → username: Google 고유 ID를 사용자명으로
name → name: 표시 이름 가져오기

보안 고려사항:
- sub(subject)는 변경되지 않는 고유 식별자
- 이메일은 변경 가능하므로 username으로 부적합
- 프라이버시 보호를 위한 최소 정보만 요청
```

**Facebook 매핑**:
```
Facebook 토큰 → Cognito 속성
email → email: 이메일 주소 (public_profile로는 제한적)
id → username: Facebook 고유 ID
name → name: 사용자 실명

주의사항:
- Facebook은 이메일 제공을 거부할 수 있음
- public_profile 권한은 기본 정보만 포함
- 추가 권한 요청시 Facebook 심사 필요
```

---

### 🔧 Lines 272-285: User Pool Client 업데이트
```hcl
# Update User Pool Client to include social providers
resource "aws_cognito_user_pool_client" "main_with_social" {
  count = (var.google_client_id != "" || var.facebook_app_id != "") ? 1 : 0
  
  name         = "${local.project_name}-client-social"
  user_pool_id = aws_cognito_user_pool.main.id

  # Include social providers
  supported_identity_providers = concat(
    ["COGNITO"],
    var.google_client_id != "" ? ["Google"] : [],
    var.facebook_app_id != "" ? ["Facebook"] : []
  )

  # Other settings remain the same as main client
  allowed_oauth_flows          = ["code"]
  allowed_oauth_scopes         = ["openid", "email", "profile"]
  allowed_oauth_flows_user_pool_client = true
  
  callback_urls = var.allowed_origins
  logout_urls   = var.allowed_origins

  access_token_validity  = 1
  id_token_validity     = 1
  refresh_token_validity = 30

  generate_secret                      = false
  prevent_user_existence_errors       = "ENABLED"
  enable_token_revocation             = true

  depends_on = [
    aws_cognito_identity_provider.google,
    aws_cognito_identity_provider.facebook
  ]
}
```

#### 🔍 Dynamic Provider List 생성
**`concat()` 함수 활용**:
```hcl
supported_identity_providers = concat(
  ["COGNITO"],                              # 기본 Cognito 로그인
  var.google_client_id != "" ? ["Google"] : [],     # Google 조건부 추가
  var.facebook_app_id != "" ? ["Facebook"] : []     # Facebook 조건부 추가
)
```

**결과 예시**:
```
Google만 설정된 경우:
["COGNITO", "Google"]

Facebook만 설정된 경우:
["COGNITO", "Facebook"]

둘 다 설정된 경우:
["COGNITO", "Google", "Facebook"]

둘 다 없는 경우:
["COGNITO"]
```

---

## 🤔 설계 결정 분석

### 💡 인증 아키텍처 전략

#### 1. **이중 풀 아키텍처**
```
User Pool (인증):
- 사용자 신원 확인
- 비밀번호 정책 강제
- 소셜 로그인 통합
- JWT 토큰 발급

Identity Pool (권한부여):
- AWS 리소스 접근 권한
- 사용자별 세밀한 제어
- 임시 자격증명 발급
- IAM 역할 매핑

장점:
- 관심사 분리 (인증 vs 권한부여)
- 유연한 권한 관리
- AWS 서비스 네이티브 통합
```

#### 2. **보안 우선 설계**
```
다층 보안:
- 강력한 비밀번호 정책
- 이메일 검증 필수
- 토큰 만료 시간 최소화
- 사용자별 폴더 격리

제로 트러스트:
- 기본적으로 모든 접근 거부
- 명시적 권한 부여만 허용
- 세션별 권한 재검증
```

#### 3. **사용자 경험 최적화**
```
편의성 기능:
- 이메일을 사용자명으로 사용
- 소셜 로그인 옵션 제공
- Hosted UI로 개발 시간 단축
- 자동 토큰 갱신

접근성:
- 다국어 지원 (Hosted UI)
- 모바일 친화적 UI
- PWA 지원
```

---

## ⚡ 실제 사용 시나리오

### 🚀 프론트엔드 통합
```javascript
// AWS Amplify 설정
import { Amplify, Auth } from 'aws-amplify';

Amplify.configure({
  Auth: {
    region: 'us-east-1',
    userPoolId: 'us-east-1_AbCdEfGhI',       // output에서 가져옴
    userPoolWebClientId: '1234567890abcdef', // output에서 가져옴
    identityPoolId: 'us-east-1:12345678-1234-1234-1234-123456789012',
    oauth: {
      domain: 'watermark-auth-dev-a1b2c3d4.auth.us-east-1.amazoncognito.com',
      scope: ['openid', 'email', 'profile'],
      redirectSignIn: 'http://localhost:3000/',
      redirectSignOut: 'http://localhost:3000/',
      responseType: 'code'
    }
  }
});

// 로그인 처리
async function signIn(email, password) {
  try {
    const user = await Auth.signIn(email, password);
    console.log('로그인 성공:', user);
    
    // AWS 자격증명 획득
    const credentials = await Auth.currentCredentials();
    console.log('AWS 자격증명:', credentials);
    
    return user;
  } catch (error) {
    console.error('로그인 실패:', error);
    throw error;
  }
}

// 소셜 로그인
async function signInWithGoogle() {
  try {
    await Auth.federatedSignIn({provider: 'Google'});
  } catch (error) {
    console.error('Google 로그인 실패:', error);
  }
}

// S3 직접 업로드 (Cognito 자격증명 사용)
import AWS from 'aws-sdk';

async function uploadToS3(file) {
  const credentials = await Auth.currentCredentials();
  
  AWS.config.update({
    region: 'us-east-1',
    credentials: credentials
  });
  
  const s3 = new AWS.S3();
  const userId = credentials.identityId;
  
  const uploadParams = {
    Bucket: 'watermark-dev-storage-a1b2c3d4',
    Key: `users/${userId}/${file.name}`,
    Body: file,
    ContentType: file.type
  };
  
  try {
    const result = await s3.upload(uploadParams).promise();
    console.log('업로드 성공:', result.Location);
    return result;
  } catch (error) {
    console.error('업로드 실패:', error);
    throw error;
  }
}
```

### 🚀 Lambda에서 인증 검증
```python
import json
import boto3
from jose import jwk, jwt
from jose.utils import base64url_decode
import requests

def lambda_handler(event, context):
    # JWT 토큰 추출
    token = event['headers'].get('Authorization', '').replace('Bearer ', '')
    
    if not token:
        return {
            'statusCode': 401,
            'body': json.dumps({'error': 'No token provided'})
        }
    
    try:
        # Cognito JWKS 엔드포인트에서 키 정보 가져오기
        region = 'us-east-1'
        user_pool_id = 'us-east-1_AbCdEfGhI'
        jwks_url = f'https://cognito-idp.{region}.amazonaws.com/{user_pool_id}/.well-known/jwks.json'
        
        jwks = requests.get(jwks_url).json()
        
        # JWT 헤더에서 키 ID 추출
        headers = jwt.get_unverified_headers(token)
        kid = headers['kid']
        
        # 해당 키 찾기
        key = None
        for k in jwks['keys']:
            if k['kid'] == kid:
                key = k
                break
        
        if not key:
            raise Exception('Key not found')
        
        # 공개키로 JWT 검증
        public_key = jwk.construct(key)
        message, encoded_sig = str(token).rsplit('.', 1)
        decoded_sig = base64url_decode(encoded_sig.encode('utf-8'))
        
        if not public_key.verify(message.encode('utf8'), decoded_sig):
            raise Exception('Invalid signature')
        
        # JWT 클레임 추출
        claims = jwt.get_unverified_claims(token)
        
        # 사용자 정보 추출
        user_id = claims['sub']
        email = claims['email']
        groups = claims.get('cognito:groups', [])
        
        # 비즈니스 로직 실행
        if 'admin' in groups:
            # 관리자 권한으로 실행
            result = admin_function(user_id, email)
        else:
            # 일반 사용자 권한으로 실행
            result = user_function(user_id, email)
        
        return {
            'statusCode': 200,
            'body': json.dumps(result)
        }
        
    except Exception as e:
        return {
            'statusCode': 401,
            'body': json.dumps({'error': 'Invalid token'})
        }

def admin_function(user_id, email):
    # 관리자만 접근 가능한 기능
    return {'message': f'Admin access granted for {email}'}

def user_function(user_id, email):
    # 일반 사용자 기능
    return {'message': f'User access granted for {email}'}
```

### 🚀 사용자 그룹 관리
```python
import boto3

def add_user_to_group(username, group_name):
    cognito = boto3.client('cognito-idp')
    user_pool_id = 'us-east-1_AbCdEfGhI'
    
    try:
        # 그룹 생성 (이미 존재하면 무시)
        try:
            cognito.create_group(
                GroupName=group_name,
                UserPoolId=user_pool_id,
                Description=f'{group_name} users'
            )
        except cognito.exceptions.GroupExistsException:
            pass
        
        # 사용자를 그룹에 추가
        cognito.admin_add_user_to_group(
            UserPoolId=user_pool_id,
            Username=username,
            GroupName=group_name
        )
        
        print(f'사용자 {username}을 {group_name} 그룹에 추가했습니다.')
        
    except Exception as e:
        print(f'그룹 추가 실패: {e}')

# 사용 예시
add_user_to_group('user@example.com', 'admin')
add_user_to_group('user2@example.com', 'user')
```

---

## 🔧 고급 설정 및 최적화

### 💼 다중 인증 (MFA) 설정
```hcl
# User Pool에 MFA 추가
resource "aws_cognito_user_pool" "main" {
  # ... 기존 설정

  # MFA 설정
  mfa_configuration = "OPTIONAL"  # OFF, ON, OPTIONAL
  
  software_token_mfa_configuration {
    enabled = true
  }

  # SMS MFA (추가 비용 발생)
  sms_configuration {
    external_id    = "example"
    sns_caller_arn = aws_iam_role.sms_role.arn
  }
}
```

### 💼 커스텀 인증 플로우
```hcl
# Lambda 트리거 설정
resource "aws_cognito_user_pool" "main" {
  # ... 기존 설정

  lambda_config {
    pre_sign_up                    = aws_lambda_function.pre_signup.arn
    post_authentication           = aws_lambda_function.post_auth.arn
    post_confirmation             = aws_lambda_function.post_confirm.arn
    pre_authentication            = aws_lambda_function.pre_auth.arn
    create_auth_challenge         = aws_lambda_function.create_auth.arn
    define_auth_challenge         = aws_lambda_function.define_auth.arn
    verify_auth_challenge_response = aws_lambda_function.verify_auth.arn
  }
}

# Pre-signup Lambda (이메일 도메인 제한 등)
resource "aws_lambda_function" "pre_signup" {
  filename         = "pre_signup.zip"
  function_name    = "${local.project_name}-pre-signup"
  role            = aws_iam_role.lambda_cognito.arn
  handler         = "index.handler"
  runtime         = "python3.9"
}
```

### 💼 고급 보안 설정
```hcl
# 위험 기반 인증
resource "aws_cognito_user_pool" "main" {
  # ... 기존 설정

  user_pool_add_ons {
    advanced_security_mode = "ENFORCED"  # OFF, AUDIT, ENFORCED
  }

  # 계정 탈취 보호
  account_recovery_setting {
    recovery_mechanism {
      name     = "admin_only"  # 의심스러운 활동시 관리자만 복구 가능
      priority = 1
    }
  }

  # 디바이스 추적
  device_configuration {
    challenge_required_on_new_device      = true
    device_only_remembered_on_user_prompt = false
  }
}
```

---

## ❗ 주의사항

### ⚠️ 토큰 보안 관리
```javascript
// ❌ 위험: localStorage에 토큰 저장
localStorage.setItem('accessToken', token);  // XSS 공격에 취약

// ✅ 안전: httpOnly 쿠키 사용 (서버 사이드에서)
res.cookie('refreshToken', refreshToken, {
  httpOnly: true,    // JavaScript로 접근 불가
  secure: true,      // HTTPS에서만 전송
  sameSite: 'strict' // CSRF 공격 방지
});

// ✅ 메모리에만 보관 (SPA에서)
let accessToken = null;  // 메모리 변수
// 페이지 새로고침시 다시 로그인 필요하지만 보안성 최대화
```

### ⚠️ CORS 설정 주의
```hcl
# ❌ 위험: 와일드카드 허용
callback_urls = ["*"]  # 모든 도메인에서 콜백 허용

# ✅ 안전: 명시적 도메인만 허용
callback_urls = [
  "https://myapp.com/callback",
  "https://www.myapp.com/callback",
  "http://localhost:3000/callback"  # 개발용
]
```

### ⚠️ 권한 에스컬레이션 방지
```json
// ❌ 위험: 과도한 권한
{
  "Effect": "Allow",
  "Action": "s3:*",
  "Resource": "*"
}

// ✅ 안전: 최소 권한 원칙
{
  "Effect": "Allow", 
  "Action": [
    "s3:GetObject",
    "s3:PutObject"
  ],
  "Resource": "arn:aws:s3:::bucket/users/${cognito-identity.amazonaws.com:sub}/*"
}
```

---

## 💡 Pro Tips

### 🎯 토큰 갱신 자동화
```javascript
// 토큰 자동 갱신 패턴
class AuthService {
  constructor() {
    this.refreshTokenTimer = null;
  }

  async signIn(email, password) {
    const session = await Auth.signIn(email, password);
    this.scheduleTokenRefresh(session.getAccessToken().getExpiration());
    return session;
  }

  scheduleTokenRefresh(expirationTime) {
    const now = new Date().getTime();
    const expiresAt = expirationTime * 1000;
    const refreshTime = expiresAt - now - (5 * 60 * 1000); // 5분 전에 갱신

    this.refreshTokenTimer = setTimeout(async () => {
      try {
        const session = await Auth.currentSession();
        console.log('토큰이 자동으로 갱신되었습니다.');
        this.scheduleTokenRefresh(session.getAccessToken().getExpiration());
      } catch (error) {
        console.error('토큰 갱신 실패:', error);
        // 로그아웃 처리
      }
    }, refreshTime);
  }

  signOut() {
    if (this.refreshTokenTimer) {
      clearTimeout(this.refreshTokenTimer);
    }
    return Auth.signOut();
  }
}
```

### 🎯 사용자 상태 관리
```javascript
// React Context로 전역 인증 상태 관리
import React, { createContext, useContext, useEffect, useState } from 'react';

const AuthContext = createContext();

export function AuthProvider({ children }) {
  const [user, setUser] = useState(null);
  const [loading, setLoading] = useState(true);

  useEffect(() => {
    checkAuthState();
  }, []);

  async function checkAuthState() {
    try {
      const user = await Auth.currentAuthenticatedUser();
      setUser(user);
    } catch (error) {
      setUser(null);
    } finally {
      setLoading(false);
    }
  }

  const value = {
    user,
    loading,
    signIn: async (email, password) => {
      const user = await Auth.signIn(email, password);
      setUser(user);
      return user;
    },
    signOut: async () => {
      await Auth.signOut();
      setUser(null);
    }
  };

  return (
    <AuthContext.Provider value={value}>
      {children}
    </AuthContext.Provider>
  );
}

export function useAuth() {
  return useContext(AuthContext);
}
```

### 🎯 에러 처리 및 사용자 피드백
```javascript
// 인증 에러 처리
function handleAuthError(error) {
  switch (error.code) {
    case 'UserNotConfirmedException':
      return '이메일 인증이 필요합니다. 이메일을 확인해주세요.';
    case 'NotAuthorizedException':
      return '이메일 또는 비밀번호가 올바르지 않습니다.';
    case 'UserNotFoundException':
      return '존재하지 않는 사용자입니다.';
    case 'TooManyRequestsException':
      return '너무 많은 요청이 발생했습니다. 잠시 후 다시 시도해주세요.';
    case 'LimitExceededException':
      return '시도 횟수가 초과되었습니다. 잠시 후 다시 시도해주세요.';
    default:
      return '로그인 중 오류가 발생했습니다. 다시 시도해주세요.';
  }
}
```

---

**다음 파일**: [`06-lambda.md`](./06-lambda.md) - 서버리스 함수와 비즈니스 로직 완전 분석
