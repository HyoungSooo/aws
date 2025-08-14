# Lambda Layers Directory

이 디렉토리에는 Lambda 함수들이 공유하는 의존성 라이브러리들이 포함됩니다.

## 📁 레이어 구조

### common/
공통 라이브러리와 유틸리티 함수들:

```
common/
├── python/
│   ├── lib/
│   │   └── python3.11/
│   │       └── site-packages/
│   │           ├── boto3/
│   │           ├── requests/
│   │           ├── Pillow/
│   │           └── ...
│   └── utils/
│       ├── __init__.py
│       ├── auth.py
│       ├── s3_helper.py
│       └── image_utils.py
└── requirements.txt
```

## 🚀 레이어 생성

### 1. 의존성 설치
```bash
cd lambda-layers/common
pip install -r requirements.txt -t python/lib/python3.11/site-packages/
```

### 2. 공통 유틸리티 작성
```python
# python/utils/s3_helper.py
import boto3

def generate_presigned_url(bucket, key, expiration=3600):
    s3_client = boto3.client('s3')
    return s3_client.generate_presigned_url(
        'get_object',
        Params={'Bucket': bucket, 'Key': key},
        ExpiresIn=expiration
    )
```

### 3. 자동 배포
```bash
terraform apply
```

## 📦 추천 라이브러리

### common/requirements.txt
```
boto3==1.34.0
botocore==1.34.0
requests==2.31.0
Pillow==10.0.0
PyJWT==2.8.0
cryptography==41.0.0
```

## 🔧 레이어 사용법

Lambda 함수에서 레이어 라이브러리 사용:

```python
# Lambda 함수에서
from utils.s3_helper import generate_presigned_url
from utils.auth import validate_jwt

def lambda_handler(event, context):
    # 레이어 함수 사용
    url = generate_presigned_url('my-bucket', 'my-key')
    return url
```
