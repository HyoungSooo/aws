# Image Watermark Serverless Architecture

이 프로젝트는 AWS 서버리스 아키텍처를 사용한 이미지 워터마크 서비스입니다.

## 🏗️ 아키텍처 개요

### 주요 구성 요소:
- **API Gateway**: RESTful API 엔드포인트
- **Lambda Functions**: 서버리스 컴퓨팅
- **S3**: 이미지 저장소
- **CloudFront**: CDN 및 엣지 캐싱
- **Cognito**: 사용자 인증 (OpenID Federation 지원)
- **SQS**: 비동기 이미지 처리 큐
- **Secrets Manager**: 보안 키 관리
- **WAF**: 웹 애플리케이션 방화벽
- **Route53**: DNS 및 헬스체크 (DR)

### 보안 기능:
- CloudFront 서명된 URL로 이미지 접근 제어
- Lambda@Edge를 통한 엣지 권한 검증
- 사용자별 S3 prefix 기반 접근 제어
- WAF를 통한 API 보호
- OAC를 통한 S3 직접 접근 차단

## 📋 사전 요구사항

1. **AWS CLI 설치 및 구성**
   ```bash
   aws configure
   ```

2. **Terraform 설치** (v1.0 이상)
   ```bash
   # Windows (Chocolatey)
   choco install terraform
   
   # macOS (Homebrew)
   brew install terraform
   ```

3. **CloudFront 키 페어 생성**
   ```bash
   # RSA 키 페어 생성
   openssl genrsa -out private_key.pem 2048
   openssl rsa -pubout -in private_key.pem -out public_key.pem
   ```

## 🚀 배포 가이드

### 1. 프로젝트 클론 및 설정
```bash
cd watermark-serverless
cp terraform.tfvars.example terraform.tfvars
```

### 2. terraform.tfvars 파일 수정
```hcl
environment = "dev"
domain_name = "yourdomain.com"  # 선택사항
alert_email = "your-email@example.com"

# OAuth 설정 (선택사항)
google_client_id = "your-google-client-id"
google_client_secret = "your-google-client-secret"
```

### 3. CloudFront 키 파일 준비
```bash
mkdir cloudfront-keys
# public_key.pem 파일을 cloudfront-keys/ 디렉토리에 복사
```

### 4. Terraform 초기화 및 배포
```bash
terraform init
terraform plan
terraform apply
```

### 5. Lambda 함수 코드 배포
```bash
# Lambda 함수 디렉토리 생성 (예제)
mkdir -p lambda-functions/api-handler
mkdir -p lambda-functions/image-processor
mkdir -p lambda-functions/edge-auth
mkdir -p lambda-functions/secret-rotation
mkdir -p lambda-layers/common

# 함수 코드 작성 후 재배포
terraform apply
```

## 📁 프로젝트 구조

```
watermark-serverless/
├── main.tf                    # 메인 설정
├── variables.tf               # 변수 정의
├── outputs.tf                 # 출력 값
├── s3.tf                     # S3 버킷 설정
├── cognito.tf                # 인증 설정
├── api-gateway.tf            # API Gateway 설정
├── lambda.tf                 # Lambda 함수
├── sqs.tf                    # SQS 큐 설정
├── secrets.tf                # Secrets Manager
├── cloudfront.tf             # CloudFront 배포
├── waf.tf                    # WAF 보안 규칙
├── route53.tf                # DNS 및 DR 설정
├── monitoring.tf             # 모니터링 설정
├── terraform.tfvars.example  # 설정 예제
├── lambda-functions/         # Lambda 함수 코드
│   ├── api-handler/
│   ├── image-processor/
│   ├── edge-auth/
│   └── secret-rotation/
├── lambda-layers/            # Lambda 레이어
│   └── common/
└── cloudfront-keys/          # CloudFront 키 파일
    └── public_key.pem
```

## 🔧 API 엔드포인트

### 인증
- `POST /auth/login` - 사용자 로그인

### 이미지 관리
- `GET /images/list` - 이미지 목록 조회
- `POST /images/upload` - 업로드용 서명된 URL 생성
- `GET /images/{id}/download` - 다운로드용 서명된 URL 생성
- `POST /images/{id}/watermark` - 워터마크 처리 요청
- `DELETE /images/{id}` - 이미지 삭제

### 헬스체크
- `GET /health` - 서비스 상태 확인

## 🔐 보안 설정

### 1. Secrets Manager 설정
```bash
# CloudFront 프라이빗 키 업데이트
aws secretsmanager update-secret \
  --secret-id watermark-serverless-cloudfront-key-dev \
  --secret-string '{"private_key":"YOUR_PRIVATE_KEY","key_pair_id":"YOUR_KEY_PAIR_ID"}'
```

### 2. OAuth 설정
1. Google Cloud Console에서 OAuth 2.0 클라이언트 생성
2. Facebook 개발자 콘솔에서 앱 생성
3. Cognito Identity Provider에 설정

### 3. 커스텀 헤더 보안
- WAF는 CloudFront에서 오는 요청의 커스텀 헤더를 검증
- 헤더 값은 Secrets Manager에서 자동 로테이션

## 📊 모니터링

### CloudWatch Dashboard
- API Gateway 메트릭
- Lambda 성능 지표
- SQS 큐 상태
- CloudFront 트래픽

### 알람 설정
- Lambda 에러율
- SQS DLQ 메시지
- CloudFront 5xx 에러
- 이미지 처리 실패

### X-Ray 트레이싱
- 전체 요청 플로우 추적
- 성능 병목 지점 분석

## 🌍 재해 복구 (DR)

### 자동 Failover
- Route53 헬스체크 기반
- Primary → Secondary 리전 자동 전환
- S3 Cross-Region Replication

### 수동 DR 테스트
```bash
# Secondary 리전으로 트래픽 전환 테스트
aws route53 change-resource-record-sets \
  --hosted-zone-id YOUR_ZONE_ID \
  --change-batch file://failover-test.json
```

## 💰 비용 최적화

### S3 Lifecycle 정책
- 30일 후 IA 스토리지로 전환
- 90일 후 Glacier로 전환
- 365일 후 자동 삭제

### Lambda 최적화
- Reserved Concurrency 설정
- 메모리 크기 최적화
- 콜드 스타트 최소화

### CloudFront 캐싱
- 엣지 캐싱으로 S3 요청 감소
- 압축 활성화

## 🧪 테스트

### 단위 테스트
```bash
# Lambda 함수 테스트
cd lambda-functions/api-handler
python -m pytest tests/

cd ../image-processor
python -m pytest tests/
```

### 통합 테스트
```bash
# API 엔드포인트 테스트
curl -X POST https://your-api-url/auth/login \
  -H "Content-Type: application/json" \
  -d '{"username":"test","password":"test123"}'
```

### 부하 테스트
```bash
# Artillery.js 사용
artillery quick --count 10 --num 100 https://your-api-url/health
```

## 🔍 트러블슈팅

### 일반적인 문제들

1. **Lambda@Edge 배포 실패**
   - us-east-1 리전에서만 생성 가능
   - IAM 역할 권한 확인

2. **CloudFront 서명된 URL 오류**
   - 키 페어 ID 확인
   - 프라이빗 키 형식 검증

3. **API Gateway CORS 오류**
   - OPTIONS 메서드 확인
   - 허용된 오리진 설정

4. **S3 접근 권한 오류**
   - Bucket Policy 확인
   - IAM 정책 검토

### 로그 확인
```bash
# Lambda 로그
aws logs describe-log-groups --log-group-name-prefix "/aws/lambda/watermark"

# API Gateway 로그
aws logs describe-log-groups --log-group-name-prefix "/aws/apigateway"
```

## 🔄 업데이트 및 유지보수

### Terraform 상태 관리
```bash
# 상태 백업
terraform state pull > terraform.tfstate.backup

# 리소스 가져오기
terraform import aws_s3_bucket.example bucket-name
```

### 롤링 업데이트
```bash
# Lambda 함수 업데이트
terraform apply -target=aws_lambda_function.api_handler
```

## 📚 참고 자료

- [AWS Lambda 모범 사례](https://docs.aws.amazon.com/lambda/latest/dg/best-practices.html)
- [CloudFront 서명된 URL](https://docs.aws.amazon.com/AmazonCloudFront/latest/DeveloperGuide/private-content-signed-urls.html)
- [API Gateway 보안](https://docs.aws.amazon.com/apigateway/latest/developerguide/security.html)
- [Cognito 인증 플로우](https://docs.aws.amazon.com/cognito/latest/developerguide/authentication-flow.html)

## 📞 지원

문제가 발생하면 다음을 확인하세요:
1. CloudWatch 로그
2. X-Ray 트레이스
3. AWS 서비스 상태 대시보드
4. 이 README의 트러블슈팅 섹션

## 📝 라이선스

이 프로젝트는 MIT 라이선스 하에 배포됩니다.
