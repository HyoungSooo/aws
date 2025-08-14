# ⚡ 06. Lambda Functions - 서버리스 함수와 비즈니스 로직 완전 분석

> **파일 역할**: 이미지 업로드, 워터마크 처리, 인증 등 핵심 비즈니스 로직을 담당하는 Lambda 함수들 구성

## 🔍 파일 개요

`lambda.tf`는 프로젝트의 **컴퓨팅 엔진**입니다. 다음과 같은 핵심 기능을 제공합니다:

- **Upload Handler** - S3 Presigned URL 생성과 업로드 처리
- **Watermark Processor** - 실제 이미지 워터마크 처리 엔진
- **Process Manager** - SQS 기반 비동기 작업 관리
- **Lambda@Edge Auth** - CloudFront 요청 인증 및 권한 검증
- **Event-Driven Architecture** - S3, SQS 이벤트 기반 자동 처리

---

## 📚 라인바이라인 분석

### 🔧 Lines 1-35: Upload Lambda Function
```hcl
# Lambda functions

# Upload function
resource "aws_lambda_function" "upload" {
  filename         = "upload-function.zip"
  function_name    = "${local.project_name}-upload"
  role            = aws_iam_role.lambda_upload.arn
  handler         = "index.handler"
  source_code_hash = filebase64sha256("upload-function.zip")
  runtime         = "python3.9"
  timeout         = var.lambda_timeout
  memory_size     = 256

  environment {
    variables = {
      BUCKET_NAME    = aws_s3_bucket.main.bucket
      KMS_KEY_ID     = aws_kms_key.main.key_id
      SQS_QUEUE_URL  = aws_sqs_queue.watermark.url
      CORS_ORIGINS   = join(",", var.allowed_origins)
    }
  }

  tracing_config {
    mode = var.enable_xray_tracing ? "Active" : "PassThrough"
  }

  dead_letter_config {
    target_arn = aws_sqs_queue.dlq.arn
  }

  tags = merge(local.common_tags, {
    Function = "Upload"
  })

  depends_on = [
    aws_iam_role_policy_attachment.lambda_upload_basic,
    aws_cloudwatch_log_group.lambda_upload,
  ]
}
```

#### 🔍 Lambda 함수 기본 구조
**Runtime과 Handler 설정**:
```
runtime = "python3.9":
- Python 3.9 실행 환경
- 빠른 콜드 스타트
- 풍부한 라이브러리 생태계
- AWS SDK 기본 포함

handler = "index.handler":
- 파일명: index.py
- 함수명: handler
- 진입점: def handler(event, context)
```

**메모리와 타임아웃 최적화**:
```
memory_size = 256:
- 256MB 메모리 할당
- 비용 효율적
- Presigned URL 생성에 충분
- CPU 성능도 비례해서 증가

timeout = var.lambda_timeout (30초):
- API Gateway 제한 (29초) 고려
- 충분한 여유시간 확보
- 무한 실행 방지
```

#### 🔍 환경변수 전략
**필수 설정값들**:
```python
# Lambda 함수 내에서 사용
import os

BUCKET_NAME = os.environ['BUCKET_NAME']     # S3 버킷명
KMS_KEY_ID = os.environ['KMS_KEY_ID']       # 암호화 키
SQS_QUEUE_URL = os.environ['SQS_QUEUE_URL'] # SQS 큐 URL
CORS_ORIGINS = os.environ['CORS_ORIGINS'].split(',')  # 허용된 오리진들

# 보안 장점:
# - 하드코딩 방지
# - 환경별 다른 설정 가능
# - 민감 정보 분리
```

#### 🔍 X-Ray 트레이싱
**`tracing_config`**:
```
Active 모드:
- 모든 요청 추적
- 상세한 성능 메트릭
- 서비스 맵 생성
- 디버깅 정보 풍부

PassThrough 모드:
- 상위 서비스에서 시작된 추적만 전달
- 비용 절약
- 선택적 모니터링

실제 활용:
- 성능 병목 지점 식별
- 외부 API 호출 시간 측정
- 에러 발생 지점 추적
```

#### 🔍 Dead Letter Queue
**에러 처리 전략**:
```
정상 처리:
Lambda 함수 실행 성공 → 정상 종료

에러 발생:
1차 시도 실패 → 자동 재시도 (2회)
재시도도 실패 → DLQ로 메시지 이동
관리자 알림 → 수동 처리 또는 재처리

장점:
- 메시지 손실 방지
- 에러 패턴 분석 가능
- 장애 복구 자동화
```

---

### 🔧 Lines 37-70: Watermark Lambda Function
```hcl
# Watermark processing function
resource "aws_lambda_function" "watermark" {
  filename         = "watermark-function.zip"
  function_name    = "${local.project_name}-watermark"
  role            = aws_iam_role.lambda_watermark.arn
  handler         = "index.handler"
  source_code_hash = filebase64sha256("watermark-function.zip")
  runtime         = "python3.9"
  timeout         = var.lambda_timeout
  memory_size     = 1024  # Higher memory for image processing

  environment {
    variables = {
      BUCKET_NAME   = aws_s3_bucket.main.bucket
      KMS_KEY_ID    = aws_kms_key.main.key_id
    }
  }

  tracing_config {
    mode = var.enable_xray_tracing ? "Active" : "PassThrough"
  }

  dead_letter_config {
    target_arn = aws_sqs_queue.dlq.arn
  }

  tags = merge(local.common_tags, {
    Function = "Watermark"
  })

  depends_on = [
    aws_iam_role_policy_attachment.lambda_watermark_basic,
    aws_cloudwatch_log_group.lambda_watermark,
  ]
}
```

#### 🔍 이미지 처리용 메모리 최적화
**`memory_size = 1024`**:
```
메모리 증가 이유:
- 이미지 파일 로딩 (원본 + 워터마크)
- PIL/Pillow 라이브러리 메모리 사용량
- 이미지 조작 중간 결과물
- 멀티 해상도 처리

성능 vs 비용:
256MB: $0.0000166667/100ms 요청
1024MB: $0.0000666667/100ms 요청 (4배)

하지만:
- 처리 시간 단축 (CPU도 4배 증가)
- 타임아웃 방지
- 전체적으로 비용 효율적
```

**실제 사용량 예시**:
```python
# 이미지 처리 메모리 사용 패턴
import psutil
import os

def handler(event, context):
    print(f"시작시 메모리: {psutil.virtual_memory().used / 1024 / 1024:.1f}MB")
    
    # 이미지 로딩
    original_image = Image.open(s3_stream)  # ~50MB
    print(f"원본 로딩 후: {psutil.virtual_memory().used / 1024 / 1024:.1f}MB")
    
    # 워터마크 로딩
    watermark = Image.open(watermark_stream)  # ~5MB
    print(f"워터마크 로딩 후: {psutil.virtual_memory().used / 1024 / 1024:.1f}MB")
    
    # 이미지 합성
    result = composite_images(original_image, watermark)  # ~55MB
    print(f"합성 후: {psutil.virtual_memory().used / 1024 / 1024:.1f}MB")
    
    # 결과 저장
    save_to_s3(result)
    print(f"저장 후: {psutil.virtual_memory().used / 1024 / 1024:.1f}MB")
```

---

### 🔧 Lines 72-105: Process Lambda Function
```hcl
# Background processing function
resource "aws_lambda_function" "process" {
  filename         = "process-function.zip"
  function_name    = "${local.project_name}-process"
  role            = aws_iam_role.lambda_process.arn
  handler         = "index.handler"
  source_code_hash = filebase64sha256("process-function.zip")
  runtime         = "python3.9"
  timeout         = 300  # 5 minutes for longer processing
  memory_size     = 512

  environment {
    variables = {
      BUCKET_NAME     = aws_s3_bucket.main.bucket
      KMS_KEY_ID      = aws_kms_key.main.key_id
      SNS_TOPIC_ARN   = aws_sns_topic.alerts.arn
    }
  }

  tracing_config {
    mode = var.enable_xray_tracing ? "Active" : "PassThrough"
  }

  dead_letter_config {
    target_arn = aws_sqs_queue.dlq.arn
  }

  tags = merge(local.common_tags, {
    Function = "Process"
  })

  depends_on = [
    aws_iam_role_policy_attachment.lambda_process_basic,
    aws_cloudwatch_log_group.lambda_process,
  ]
}
```

#### 🔍 장시간 처리용 설정
**`timeout = 300` (5분)**:
```
긴 타임아웃이 필요한 작업들:
- 대용량 이미지 처리 (4K, 8K 이미지)
- 배치 워터마크 처리
- 썸네일 다중 사이즈 생성
- 메타데이터 추출 및 분석
- 외부 API 호출 (OCR, AI 분석 등)

SQS 연동 고려사항:
- SQS visibility timeout (180초) < Lambda timeout (300초)
- 처리 완료 전에 다른 Lambda에서 같은 메시지 처리 방지
- 적절한 배치 처리로 효율성 극대화
```

**비동기 처리 패턴**:
```python
# 비동기 처리 예시
def handler(event, context):
    # SQS에서 배치로 메시지 수신
    for record in event['Records']:
        message_body = json.loads(record['body'])
        
        try:
            # 개별 메시지 처리
            process_single_image(message_body)
            
            # 처리 완료시 SQS에서 메시지 삭제 (자동)
            print(f"처리 완료: {message_body['key']}")
            
        except Exception as e:
            # 에러 발생시 메시지는 DLQ로 이동
            print(f"처리 실패: {e}")
            # SQS에서 자동으로 DLQ 이동 처리
            
            # SNS로 즉시 알림
            sns_client.publish(
                TopicArn=SNS_TOPIC_ARN,
                Subject="이미지 처리 실패",
                Message=f"파일: {message_body['key']}\n오류: {str(e)}"
            )
```

---

### 🔧 Lines 107-145: Lambda@Edge Auth Function
```hcl
# Lambda@Edge function for authentication
resource "aws_lambda_function" "edge_auth" {
  filename         = "edge-auth-function.zip"
  function_name    = "${local.project_name}-edge-auth"
  role            = aws_iam_role.lambda_edge.arn
  handler         = "index.handler"
  source_code_hash = filebase64sha256("edge-auth-function.zip")
  runtime         = "python3.9"
  timeout         = 30
  memory_size     = 128
  publish         = true  # Required for Lambda@Edge

  environment {
    variables = {
      USER_POOL_ID = aws_cognito_user_pool.main.id
      REGION       = var.primary_region
    }
  }

  tags = merge(local.common_tags, {
    Function = "EdgeAuth"
  })

  depends_on = [
    aws_iam_role_policy_attachment.lambda_edge_basic,
    aws_cloudwatch_log_group.lambda_edge,
  ]
}
```

#### 🔍 Lambda@Edge 특별 요구사항
**`publish = true`**:
```
Lambda@Edge 제약사항:
- 버전된 함수만 사용 가능 ($LATEST 불가)
- 함수 코드 변경시 새 버전 자동 생성
- CloudFront에서 특정 버전 참조 필요

자동 버전 관리:
terraform apply → 코드 변경 감지 → 새 버전 생성 → CloudFront 업데이트

장점:
- 불변성 보장 (배포된 버전은 변경 불가)
- 롤백 용이성
- A/B 테스팅 가능
```

**엣지 로케이션 제약사항**:
```
메모리: 최대 512MB (우리는 128MB 사용)
타임아웃: 최대 30초
환경변수: 사용 가능하지만 제한적
네트워크: VPC 접근 불가
로그: 각 엣지 로케이션의 CloudWatch에 분산 저장

최적화 전략:
- 최소한의 메모리와 타임아웃
- 외부 의존성 최소화
- 캐시 활용으로 성능 최적화
```

#### 🔍 CloudFront 인증 패턴
```python
# Lambda@Edge 인증 예시
import json
import jwt
import requests
from urllib.parse import parse_qs

def handler(event, context):
    request = event['Records'][0]['cf']['request']
    headers = request['headers']
    
    # Authorization 헤더 확인
    auth_header = headers.get('authorization', [{}])[0].get('value', '')
    
    if not auth_header.startswith('Bearer '):
        return unauthorized_response()
    
    token = auth_header[7:]  # 'Bearer ' 제거
    
    try:
        # JWT 토큰 검증 (캐시된 JWKS 사용)
        payload = verify_token(token)
        
        # 사용자 정보를 요청 헤더에 추가
        request['headers']['x-user-id'] = [{'key': 'X-User-Id', 'value': payload['sub']}]
        request['headers']['x-user-email'] = [{'key': 'X-User-Email', 'value': payload['email']}]
        
        return request  # 인증 성공, 요청 계속
        
    except Exception as e:
        print(f"인증 실패: {e}")
        return unauthorized_response()

def unauthorized_response():
    return {
        'status': '401',
        'statusDescription': 'Unauthorized',
        'headers': {
            'www-authenticate': [{'key': 'WWW-Authenticate', 'value': 'Bearer realm="api"'}]
        },
        'body': 'Unauthorized'
    }
```

---

### 🔧 Lines 147-190: SQS Event Source Mapping
```hcl
# SQS trigger for process function
resource "aws_lambda_event_source_mapping" "sqs_watermark" {
  event_source_arn = aws_sqs_queue.watermark.arn
  function_name    = aws_lambda_function.process.arn
  batch_size       = 10
  maximum_batching_window_in_seconds = 5

  scaling_config {
    maximum_concurrency = 100
  }

  depends_on = [
    aws_iam_role_policy_attachment.lambda_process_sqs
  ]
}

# S3 bucket notification
resource "aws_s3_bucket_notification" "bucket_notification" {
  bucket = aws_s3_bucket.main.id

  lambda_function {
    lambda_function_arn = aws_lambda_function.watermark.arn
    events              = ["s3:ObjectCreated:*"]
    filter_prefix       = "uploads/"
    filter_suffix       = ".jpg"
  }

  lambda_function {
    lambda_function_arn = aws_lambda_function.watermark.arn
    events              = ["s3:ObjectCreated:*"]
    filter_prefix       = "uploads/"
    filter_suffix       = ".png"
  }

  depends_on = [aws_lambda_permission.s3_invoke]
}
```

#### 🔍 SQS 배치 처리 최적화
**`batch_size = 10`**:
```
배치 처리 장점:
- Lambda 콜드 스타트 비용 절약
- 처리 효율성 증대
- 네트워크 오버헤드 감소

최적 배치 크기 선택:
- 너무 작음 (1-2): 콜드 스타트 오버헤드
- 너무 큼 (50+): 타임아웃 리스크, 메모리 부족
- 적정선 (10): 성능과 안정성 균형

실제 처리 시간:
단일 이미지: 3초
10개 배치: 25초 (2.5초/이미지, 콜드 스타트 절약)
```

**`maximum_batching_window_in_seconds = 5`**:
```
대기 시간 전략:
- 메시지가 도착하면 최대 5초 대기
- 5초 내에 10개 모이면 즉시 처리
- 5초 후에는 현재까지 모인 메시지로 처리

실시간 vs 배치 균형:
- 5초는 사용자가 기다릴 수 있는 시간
- 너무 긴 대기는 사용자 경험 저하
- 충분한 배치 효과
```

#### 🔍 동시성 제어
**`maximum_concurrency = 100`**:
```
동시 실행 제한 이유:
- S3 API rate limit 보호
- 메모리 사용량 제어
- 비용 폭탄 방지
- 다른 서비스 영향 최소화

스케일링 패턴:
낮은 부하: 1-5개 동시 실행
보통 부하: 10-30개 동시 실행
높은 부하: 50-100개 동시 실행
급증 부하: 100개 제한으로 안정성 확보
```

#### 🔍 S3 이벤트 필터링
**이벤트 기반 자동화**:
```
트리거 조건:
- 이벤트: s3:ObjectCreated:* (PUT, POST, COPY 등)
- 경로: uploads/ 폴더에서만
- 확장자: .jpg, .png 파일만

처리 플로우:
1. 사용자가 uploads/user123/photo.jpg 업로드
2. S3 이벤트 발생
3. Lambda 자동 트리거
4. 워터마크 처리 시작
5. 결과를 processed/user123/photo.jpg에 저장

자동화 효과:
- 실시간 처리
- 관리자 개입 불필요
- 확장성 자동 보장
```

---

### 🔧 Lines 192-250: IAM Roles 정의
```hcl
# IAM roles for Lambda functions

# Upload function role
resource "aws_iam_role" "lambda_upload" {
  name = "${local.project_name}-lambda-upload-role"

  assume_role_policy = jsonencode({
    Version = "2012-10-17"
    Statement = [
      {
        Action = "sts:AssumeRole"
        Effect = "Allow"
        Principal = {
          Service = "lambda.amazonaws.com"
        }
      }
    ]
  })

  tags = local.common_tags
}

# Watermark function role
resource "aws_iam_role" "lambda_watermark" {
  name = "${local.project_name}-lambda-watermark-role"

  assume_role_policy = jsonencode({
    Version = "2012-10-17"
    Statement = [
      {
        Action = "sts:AssumeRole"
        Effect = "Allow"
        Principal = {
          Service = "lambda.amazonaws.com"
        }
      }
    ]
  })

  tags = local.common_tags
}

# Process function role
resource "aws_iam_role" "lambda_process" {
  name = "${local.project_name}-lambda-process-role"

  assume_role_policy = jsonencode({
    Version = "2012-10-17"
    Statement = [
      {
        Action = "sts:AssumeRole"
        Effect = "Allow"
        Principal = {
          Service = "lambda.amazonaws.com"
        }
      }
    ]
  })

  tags = local.common_tags
}

# Lambda@Edge role
resource "aws_iam_role" "lambda_edge" {
  name = "${local.project_name}-lambda-edge-role"

  assume_role_policy = jsonencode({
    Version = "2012-10-17"
    Statement = [
      {
        Action = "sts:AssumeRole"
        Effect = "Allow"
        Principal = {
          Service = [
            "lambda.amazonaws.com",
            "edgelambda.amazonaws.com"
          ]
        }
      }
    ]
  })

  tags = local.common_tags
}
```

#### 🔍 Lambda@Edge 특별 Principal
**`edgelambda.amazonaws.com`**:
```
일반 Lambda:
"Service": "lambda.amazonaws.com"

Lambda@Edge:
"Service": [
  "lambda.amazonaws.com",
  "edgelambda.amazonaws.com"
]

이중 Principal 필요 이유:
- lambda.amazonaws.com: 함수 생성/업데이트
- edgelambda.amazonaws.com: 엣지에서 실행
- CloudFront 서비스에서 역할 assume 필요
```

---

### 🔧 Lines 252-350: IAM 정책 연결
```hcl
# Policy attachments

# Basic execution role for all functions
resource "aws_iam_role_policy_attachment" "lambda_upload_basic" {
  role       = aws_iam_role.lambda_upload.name
  policy_arn = "arn:aws:iam::aws:policy/service-role/AWSLambdaBasicExecutionRole"
}

resource "aws_iam_role_policy_attachment" "lambda_watermark_basic" {
  role       = aws_iam_role.lambda_watermark.name
  policy_arn = "arn:aws:iam::aws:policy/service-role/AWSLambdaBasicExecutionRole"
}

resource "aws_iam_role_policy_attachment" "lambda_process_basic" {
  role       = aws_iam_role.lambda_process.name
  policy_arn = "arn:aws:iam::aws:policy/service-role/AWSLambdaBasicExecutionRole"
}

resource "aws_iam_role_policy_attachment" "lambda_edge_basic" {
  role       = aws_iam_role.lambda_edge.name
  policy_arn = "arn:aws:iam::aws:policy/service-role/AWSLambdaBasicExecutionRole"
}

# X-Ray tracing (conditional)
resource "aws_iam_role_policy_attachment" "lambda_xray" {
  count      = var.enable_xray_tracing ? 4 : 0
  role       = [
    aws_iam_role.lambda_upload.name,
    aws_iam_role.lambda_watermark.name,
    aws_iam_role.lambda_process.name,
    aws_iam_role.lambda_edge.name
  ][count.index]
  policy_arn = "arn:aws:iam::aws:policy/AWSXRayDaemonWriteAccess"
}
```

#### 🔍 AWS 관리형 정책 활용
**`AWSLambdaBasicExecutionRole`**:
```json
{
  "Version": "2012-10-17",
  "Statement": [
    {
      "Effect": "Allow",
      "Action": [
        "logs:CreateLogGroup",
        "logs:CreateLogStream", 
        "logs:PutLogEvents"
      ],
      "Resource": "arn:aws:logs:*:*:*"
    }
  ]
}
```

**기본 권한 포함 내용**:
```
CloudWatch Logs:
- 로그 그룹 생성
- 로그 스트림 생성
- 로그 이벤트 쓰기

장점:
- AWS에서 관리하는 정책
- 보안 업데이트 자동 적용
- 표준 권한 제공
- 커스텀 정책 복잡도 감소
```

#### 🔍 조건부 X-Ray 권한
**동적 정책 연결**:
```hcl
count = var.enable_xray_tracing ? 4 : 0
role = [
  aws_iam_role.lambda_upload.name,
  aws_iam_role.lambda_watermark.name,
  aws_iam_role.lambda_process.name,
  aws_iam_role.lambda_edge.name
][count.index]
```

**스마트 배열 인덱싱**:
```
X-Ray 활성화시:
count.index = 0 → lambda_upload
count.index = 1 → lambda_watermark  
count.index = 2 → lambda_process
count.index = 3 → lambda_edge

X-Ray 비활성화시:
count = 0 → 정책 연결 안함
```

---

### 🔧 Lines 352-450: 커스텀 정책들
```hcl
# Custom policies for specific functions

# Upload function - S3 and SQS access
resource "aws_iam_role_policy" "lambda_upload_policy" {
  name = "${local.project_name}-lambda-upload-policy"
  role = aws_iam_role.lambda_upload.id

  policy = jsonencode({
    Version = "2012-10-17"
    Statement = [
      {
        Effect = "Allow"
        Action = [
          "s3:GetObject",
          "s3:PutObject",
          "s3:DeleteObject",
          "s3:GetObjectVersion"
        ]
        Resource = "${aws_s3_bucket.main.arn}/*"
      },
      {
        Effect = "Allow"
        Action = [
          "sqs:SendMessage",
          "sqs:GetQueueAttributes"
        ]
        Resource = aws_sqs_queue.watermark.arn
      },
      {
        Effect = "Allow"
        Action = [
          "kms:Decrypt",
          "kms:GenerateDataKey"
        ]
        Resource = aws_kms_key.main.arn
      }
    ]
  })
}

# Watermark function - S3 access
resource "aws_iam_role_policy" "lambda_watermark_policy" {
  name = "${local.project_name}-lambda-watermark-policy"
  role = aws_iam_role.lambda_watermark.id

  policy = jsonencode({
    Version = "2012-10-17"
    Statement = [
      {
        Effect = "Allow"
        Action = [
          "s3:GetObject",
          "s3:PutObject",
          "s3:GetObjectVersion"
        ]
        Resource = "${aws_s3_bucket.main.arn}/*"
      },
      {
        Effect = "Allow"
        Action = [
          "kms:Decrypt",
          "kms:GenerateDataKey"
        ]
        Resource = aws_kms_key.main.arn
      }
    ]
  })
}

# Process function - S3, SQS, and SNS access
resource "aws_iam_role_policy" "lambda_process_policy" {
  name = "${local.project_name}-lambda-process-policy"
  role = aws_iam_role.lambda_process.id

  policy = jsonencode({
    Version = "2012-10-17"
    Statement = [
      {
        Effect = "Allow"
        Action = [
          "s3:GetObject",
          "s3:PutObject",
          "s3:DeleteObject",
          "s3:GetObjectVersion"
        ]
        Resource = "${aws_s3_bucket.main.arn}/*"
      },
      {
        Effect = "Allow"
        Action = [
          "sqs:ReceiveMessage",
          "sqs:DeleteMessage",
          "sqs:GetQueueAttributes"
        ]
        Resource = aws_sqs_queue.watermark.arn
      },
      {
        Effect = "Allow"
        Action = [
          "sns:Publish"
        ]
        Resource = aws_sns_topic.alerts.arn
      },
      {
        Effect = "Allow"
        Action = [
          "kms:Decrypt",
          "kms:GenerateDataKey"
        ]
        Resource = aws_kms_key.main.arn
      }
    ]
  })
}
```

#### 🔍 함수별 권한 분리 전략
**Upload 함수 권한**:
```
S3 권한:
- GetObject: Presigned URL 검증
- PutObject: 직접 업로드 (필요시)
- DeleteObject: 임시 파일 정리
- GetObjectVersion: 버전 관리

SQS 권한:
- SendMessage: 워터마크 작업 큐잉
- GetQueueAttributes: 큐 상태 확인

최소 권한 원칙:
- 읽기/쓰기만 가능, 버킷 설정 변경 불가
- 특정 큐에만 메시지 전송 가능
```

**Watermark 함수 권한**:
```
단순화된 권한:
- S3 읽기/쓰기만 (SQS 불필요)
- 이미지 처리에 집중
- 외부 통신 최소화

보안 장점:
- 공격 표면 최소화
- 권한 에스컬레이션 방지
- 감사 추적 용이
```

**Process 함수 권한**:
```
확장된 권한:
- S3: 배치 처리용 전체 권한
- SQS: 메시지 수신/삭제
- SNS: 알림 발송

백그라운드 처리:
- 장시간 실행되는 작업
- 에러 처리 및 알림
- 시스템 관리 기능
```

---

### 🔧 Lines 452-480: CloudWatch 로그 그룹
```hcl
# CloudWatch log groups
resource "aws_cloudwatch_log_group" "lambda_upload" {
  name              = "/aws/lambda/${aws_lambda_function.upload.function_name}"
  retention_in_days = 30
  kms_key_id       = aws_kms_key.main.arn

  tags = local.common_tags
}

resource "aws_cloudwatch_log_group" "lambda_watermark" {
  name              = "/aws/lambda/${aws_lambda_function.watermark.function_name}"
  retention_in_days = 30
  kms_key_id       = aws_kms_key.main.arn

  tags = local.common_tags
}

resource "aws_cloudwatch_log_group" "lambda_process" {
  name              = "/aws/lambda/${aws_lambda_function.process.function_name}"
  retention_in_days = 30
  kms_key_id       = aws_kms_key.main.arn

  tags = local.common_tags
}

resource "aws_cloudwatch_log_group" "lambda_edge" {
  name              = "/aws/lambda/${aws_lambda_function.edge_auth.function_name}"
  retention_in_days = 7  # Edge logs are distributed, shorter retention
  kms_key_id       = aws_kms_key.main.arn

  tags = local.common_tags
}
```

#### 🔍 로그 보존 정책
**`retention_in_days = 30`**:
```
비용 vs 유용성:
- 30일: 충분한 디버깅 기간
- 비용 효율적 (무제한 보관 비용 높음)
- 규정 준수 (일반적인 로그 보존 기간)

실제 활용:
- 최근 1주일: 즉시 디버깅
- 2-4주: 패턴 분석, 성능 튜닝
- 1개월 이후: 보관 필요성 낮음
```

**Lambda@Edge 로그 특별 처리**:
```
retention_in_days = 7 (짧은 보존):

이유:
- 전 세계 엣지 로케이션에 분산 저장
- 수집/분석이 복잡함
- 단순한 인증 로직 (복잡한 디버깅 불필요)
- 비용 최적화

엣지 로그 특성:
- 지역별로 분산 저장
- 통합 뷰 제공 안됨
- CloudWatch Insights 사용 제한적
```

#### 🔍 로그 암호화
**`kms_key_id = aws_kms_key.main.arn`**:
```
로그 암호화 필요성:
- 사용자 정보 포함 가능성
- 시스템 내부 정보 보호
- 규정 준수 (GDPR, HIPAA 등)

암호화 적용:
- 로그 저장시 자동 암호화
- 조회시 자동 복호화
- KMS 키 권한 필요
```

---

## 🤔 설계 결정 분석

### 💡 서버리스 아키텍처 전략

#### 1. **함수 분리 원칙**
```
단일 책임 원칙:
- Upload: Presigned URL 생성만
- Watermark: 이미지 처리만
- Process: 배치 작업 관리
- Edge Auth: 인증만

장점:
- 독립적 스케일링
- 장애 격리
- 코드 복잡도 감소
- 테스트 용이성
```

#### 2. **이벤트 기반 설계**
```
비동기 처리 플로우:
S3 Upload → SQS Message → Lambda Processing → SNS Notification

실시간 vs 배치:
- 실시간: 사용자 응답 (Upload)
- 배치: 백그라운드 처리 (Watermark, Process)

장점:
- 사용자 응답 시간 최적화
- 시스템 안정성 증대
- 피크 트래픽 대응
```

#### 3. **보안 심화 방어**
```
다층 보안:
- IAM: 함수별 최소 권한
- KMS: 데이터 암호화
- VPC: 네트워크 격리 (옵션)
- WAF: 애플리케이션 보호

제로 트러스트:
- 모든 요청 검증
- 내부 통신도 인증
- 권한 정기 검토
```

---

## ⚡ 실제 사용 시나리오

### 🚀 이미지 업로드 플로우
```python
# Upload Lambda 함수 예시
import json
import boto3
import uuid
from datetime import datetime, timedelta

s3_client = boto3.client('s3')
sqs_client = boto3.client('sqs')

def handler(event, context):
    try:
        # 요청 파라미터 추출
        body = json.loads(event['body'])
        filename = body['filename']
        content_type = body['content_type']
        user_id = event['requestContext']['authorizer']['claims']['sub']
        
        # 고유한 파일 키 생성
        file_extension = filename.split('.')[-1]
        unique_filename = f"{uuid.uuid4()}.{file_extension}"
        s3_key = f"uploads/{user_id}/{unique_filename}"
        
        # Presigned URL 생성
        presigned_url = s3_client.generate_presigned_url(
            'put_object',
            Params={
                'Bucket': BUCKET_NAME,
                'Key': s3_key,
                'ContentType': content_type,
                'ServerSideEncryption': 'aws:kms',
                'SSEKMSKeyId': KMS_KEY_ID,
                'Metadata': {
                    'original-filename': filename,
                    'user-id': user_id,
                    'upload-timestamp': datetime.now().isoformat()
                }
            },
            ExpiresIn=3600  # 1시간 유효
        )
        
        # SQS에 처리 작업 큐잉
        sqs_message = {
            'bucket': BUCKET_NAME,
            'key': s3_key,
            'user_id': user_id,
            'original_filename': filename,
            'processing_type': 'watermark'
        }
        
        sqs_client.send_message(
            QueueUrl=SQS_QUEUE_URL,
            MessageBody=json.dumps(sqs_message),
            MessageGroupId=user_id,  # FIFO 큐용
            MessageDeduplicationId=unique_filename
        )
        
        return {
            'statusCode': 200,
            'headers': {
                'Access-Control-Allow-Origin': '*',
                'Content-Type': 'application/json'
            },
            'body': json.dumps({
                'upload_url': presigned_url,
                'file_id': unique_filename,
                'expires_in': 3600
            })
        }
        
    except Exception as e:
        print(f"Upload URL 생성 실패: {e}")
        return {
            'statusCode': 500,
            'body': json.dumps({'error': 'Internal server error'})
        }
```

### 🚀 워터마크 처리 엔진
```python
# Watermark Lambda 함수 예시
import json
import boto3
from PIL import Image, ImageDraw, ImageFont
import io

s3_client = boto3.client('s3')

def handler(event, context):
    try:
        # S3 이벤트에서 정보 추출
        for record in event['Records']:
            bucket = record['s3']['bucket']['name']
            key = record['s3']['object']['key']
            
            # 업로드 폴더의 파일만 처리
            if not key.startswith('uploads/'):
                continue
                
            # 원본 이미지 다운로드
            response = s3_client.get_object(Bucket=bucket, Key=key)
            image_content = response['Body'].read()
            
            # PIL로 이미지 로딩
            original_image = Image.open(io.BytesIO(image_content))
            
            # 워터마크 적용
            watermarked_image = apply_watermark(original_image)
            
            # 결과 이미지를 바이트로 변환
            output_buffer = io.BytesIO()
            watermarked_image.save(output_buffer, format='JPEG', quality=90)
            output_buffer.seek(0)
            
            # 처리된 이미지를 processed 폴더에 저장
            processed_key = key.replace('uploads/', 'processed/')
            
            s3_client.put_object(
                Bucket=bucket,
                Key=processed_key,
                Body=output_buffer.getvalue(),
                ContentType='image/jpeg',
                ServerSideEncryption='aws:kms',
                SSEKMSKeyId=KMS_KEY_ID,
                Metadata={
                    'processed-timestamp': datetime.now().isoformat(),
                    'processing-type': 'watermark',
                    'original-key': key
                }
            )
            
            print(f"워터마크 처리 완료: {key} → {processed_key}")
            
    except Exception as e:
        print(f"워터마크 처리 실패: {e}")
        raise

def apply_watermark(image):
    # 이미지 복사본 생성
    watermarked = image.copy()
    
    # 투명 레이어 생성
    transparent = Image.new('RGBA', watermarked.size, (0, 0, 0, 0))
    draw = ImageDraw.Draw(transparent)
    
    # 워터마크 텍스트 설정
    text = "© WaterMark Service"
    font_size = max(watermarked.size) // 30  # 이미지 크기에 비례
    
    try:
        font = ImageFont.truetype("/var/task/fonts/arial.ttf", font_size)
    except:
        font = ImageFont.load_default()
    
    # 텍스트 크기 계산
    bbox = draw.textbbox((0, 0), text, font=font)
    text_width = bbox[2] - bbox[0]
    text_height = bbox[3] - bbox[1]
    
    # 우하단에 워터마크 배치
    margin = 20
    position = (
        watermarked.size[0] - text_width - margin,
        watermarked.size[1] - text_height - margin
    )
    
    # 반투명 워터마크 그리기
    draw.text(position, text, font=font, fill=(255, 255, 255, 128))
    
    # 원본 이미지에 워터마크 합성
    watermarked.paste(transparent, (0, 0), transparent)
    
    return watermarked
```

### 🚀 Lambda@Edge 인증
```python
# Edge Auth Lambda 함수 예시
import json
import jwt
import requests
import time
from urllib.parse import parse_qs

# JWKS 캐시 (전역 변수로 콜드 스타트 최적화)
JWKS_CACHE = {}
CACHE_EXPIRY = 3600  # 1시간

def handler(event, context):
    request = event['Records'][0]['cf']['request']
    
    try:
        # Authorization 헤더 확인
        auth_header = get_header_value(request['headers'], 'authorization')
        
        if not auth_header or not auth_header.startswith('Bearer '):
            return create_auth_response(401, 'Missing or invalid authorization header')
        
        token = auth_header[7:]  # 'Bearer ' 제거
        
        # JWT 토큰 검증
        payload = verify_jwt_token(token)
        
        # 사용자 정보를 헤더에 추가
        request['headers']['x-user-id'] = [{'key': 'X-User-Id', 'value': payload['sub']}]
        request['headers']['x-user-email'] = [{'key': 'X-User-Email', 'value': payload['email']}]
        
        # 관리자 권한 확인
        groups = payload.get('cognito:groups', [])
        if 'admin' in groups:
            request['headers']['x-user-role'] = [{'key': 'X-User-Role', 'value': 'admin'}]
        else:
            request['headers']['x-user-role'] = [{'key': 'X-User-Role', 'value': 'user'}]
        
        return request  # 인증 성공
        
    except Exception as e:
        print(f"인증 실패: {e}")
        return create_auth_response(401, 'Authentication failed')

def verify_jwt_token(token):
    global JWKS_CACHE
    
    # JWT 헤더 디코딩
    header = jwt.get_unverified_header(token)
    kid = header['kid']
    
    # JWKS 캐시 확인
    current_time = time.time()
    if kid not in JWKS_CACHE or current_time - JWKS_CACHE[kid]['timestamp'] > CACHE_EXPIRY:
        # JWKS 새로 가져오기
        jwks_url = f"https://cognito-idp.{REGION}.amazonaws.com/{USER_POOL_ID}/.well-known/jwks.json"
        jwks_response = requests.get(jwks_url, timeout=5)
        jwks = jwks_response.json()
        
        # 캐시 업데이트
        for key in jwks['keys']:
            JWKS_CACHE[key['kid']] = {
                'key': key,
                'timestamp': current_time
            }
    
    if kid not in JWKS_CACHE:
        raise Exception('Key not found in JWKS')
    
    public_key = jwt.algorithms.RSAAlgorithm.from_jwk(JWKS_CACHE[kid]['key'])
    
    # JWT 검증
    payload = jwt.decode(
        token,
        public_key,
        algorithms=['RS256'],
        audience=CLIENT_ID,
        issuer=f"https://cognito-idp.{REGION}.amazonaws.com/{USER_POOL_ID}"
    )
    
    return payload

def get_header_value(headers, header_name):
    header_name_lower = header_name.lower()
    for key, value_list in headers.items():
        if key.lower() == header_name_lower:
            return value_list[0]['value'] if value_list else None
    return None

def create_auth_response(status_code, message):
    return {
        'status': str(status_code),
        'statusDescription': 'Unauthorized' if status_code == 401 else 'Forbidden',
        'headers': {
            'www-authenticate': [{'key': 'WWW-Authenticate', 'value': 'Bearer'}],
            'content-type': [{'key': 'Content-Type', 'value': 'application/json'}]
        },
        'body': json.dumps({'error': message})
    }
```

---

## 🔧 고급 최적화 및 패턴

### 💼 콜드 스타트 최적화
```python
# 전역 변수로 연결 재사용
import boto3

# 모듈 레벨에서 클라이언트 초기화 (콜드 스타트시 1회만)
s3_client = boto3.client('s3')
sqs_client = boto3.client('sqs')

# 커넥션 풀 설정
from botocore.config import Config

config = Config(
    retries={'max_attempts': 3},
    max_pool_connections=50
)

s3_client = boto3.client('s3', config=config)

def handler(event, context):
    # 웜 스타트시 클라이언트 재사용
    pass
```

### 💼 에러 처리 패턴
```python
import traceback
from functools import wraps

def lambda_error_handler(func):
    @wraps(func)
    def wrapper(event, context):
        try:
            return func(event, context)
        except Exception as e:
            error_details = {
                'error': str(e),
                'traceback': traceback.format_exc(),
                'event': event,
                'context': {
                    'request_id': context.aws_request_id,
                    'function_name': context.function_name,
                    'remaining_time': context.get_remaining_time_in_millis()
                }
            }
            
            print(json.dumps(error_details))
            
            # SNS로 에러 알림
            sns_client.publish(
                TopicArn=SNS_TOPIC_ARN,
                Subject=f"Lambda Error: {context.function_name}",
                Message=json.dumps(error_details, indent=2)
            )
            
            return {
                'statusCode': 500,
                'body': json.dumps({'error': 'Internal server error'})
            }
    return wrapper

@lambda_error_handler
def handler(event, context):
    # 비즈니스 로직
    pass
```

### 💼 성능 모니터링
```python
import time
from contextlib import contextmanager

@contextmanager
def performance_monitor(operation_name):
    start_time = time.time()
    try:
        yield
    finally:
        duration = time.time() - start_time
        print(f"PERFORMANCE: {operation_name} took {duration:.3f} seconds")
        
        # CloudWatch 커스텀 메트릭
        cloudwatch.put_metric_data(
            Namespace='Lambda/Performance',
            MetricData=[
                {
                    'MetricName': operation_name,
                    'Value': duration,
                    'Unit': 'Seconds',
                    'Dimensions': [
                        {
                            'Name': 'FunctionName',
                            'Value': context.function_name
                        }
                    ]
                }
            ]
        )

def handler(event, context):
    with performance_monitor('S3Upload'):
        s3_client.put_object(...)
    
    with performance_monitor('ImageProcessing'):
        process_image(...)
```

---

## ❗ 주의사항

### ⚠️ 메모리 사용량 모니터링
```python
import psutil

def handler(event, context):
    # 메모리 사용량 체크
    memory_usage = psutil.virtual_memory().percent
    
    if memory_usage > 80:
        print(f"WARNING: High memory usage: {memory_usage}%")
        
        # 가비지 컬렉션 강제 실행
        import gc
        gc.collect()
    
    # 대용량 파일 스트리밍 처리
    def process_large_file(bucket, key):
        response = s3_client.get_object(Bucket=bucket, Key=key)
        
        # 전체 파일을 메모리에 로딩하지 않고 스트리밍
        for chunk in response['Body'].iter_chunks(chunk_size=1024*1024):  # 1MB 청크
            process_chunk(chunk)
```

### ⚠️ 타임아웃 처리
```python
def handler(event, context):
    start_time = time.time()
    remaining_time = context.get_remaining_time_in_millis()
    
    for item in large_dataset:
        # 남은 시간 체크
        if context.get_remaining_time_in_millis() < 30000:  # 30초 남음
            print("Approaching timeout, saving progress...")
            save_checkpoint(processed_items)
            break
            
        process_item(item)
```

### ⚠️ DLQ 메시지 처리
```python
# DLQ 메시지 재처리 Lambda
def dlq_handler(event, context):
    for record in event['Records']:
        try:
            # 원본 메시지 복원
            original_message = json.loads(record['body'])
            
            # 에러 원인 분석
            error_count = int(record['attributes'].get('ApproximateReceiveCount', 0))
            
            if error_count < 3:
                # 재처리 시도
                retry_processing(original_message)
            else:
                # 영구 실패로 간주, 알림 발송
                send_permanent_failure_alert(original_message)
                
        except Exception as e:
            print(f"DLQ 처리 실패: {e}")
```

---

## 💡 Pro Tips

### 🎯 Lambda Layer 활용
```hcl
# 공통 라이브러리 레이어
resource "aws_lambda_layer_version" "common_libraries" {
  filename   = "common-libraries-layer.zip"
  layer_name = "${local.project_name}-common-libraries"

  compatible_runtimes = ["python3.9"]
  
  description = "Common libraries for image processing"
}

# Lambda 함수에서 레이어 사용
resource "aws_lambda_function" "watermark" {
  # ... 기존 설정
  
  layers = [aws_lambda_layer_version.common_libraries.arn]
}
```

### 🎯 환경별 설정 관리
```python
import os

class Config:
    def __init__(self):
        self.environment = os.environ.get('ENVIRONMENT', 'dev')
        self.debug = self.environment != 'prod'
        
        # 환경별 다른 설정
        if self.environment == 'prod':
            self.max_image_size = 50 * 1024 * 1024  # 50MB
            self.quality = 95
            self.watermark_opacity = 0.3
        else:
            self.max_image_size = 10 * 1024 * 1024  # 10MB
            self.quality = 80
            self.watermark_opacity = 0.5

config = Config()

def handler(event, context):
    if config.debug:
        print(f"Debug mode: {event}")
```

### 🎯 배치 처리 최적화
```python
def handler(event, context):
    # SQS 배치 메시지 병렬 처리
    import concurrent.futures
    
    with concurrent.futures.ThreadPoolExecutor(max_workers=5) as executor:
        futures = []
        
        for record in event['Records']:
            future = executor.submit(process_single_message, record)
            futures.append(future)
        
        # 모든 작업 완료 대기
        for future in concurrent.futures.as_completed(futures):
            try:
                result = future.result()
                print(f"처리 완료: {result}")
            except Exception as e:
                print(f"처리 실패: {e}")
```

---

**다음 파일**: [`09-sqs.md`](./09-sqs.md) - 메시지 큐와 비동기 처리 완전 분석
