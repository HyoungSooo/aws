# Lambda Functions Directory

이 디렉토리에는 다음 Lambda 함수들의 소스 코드가 포함됩니다:

## 📁 함수 구조

### api-handler/
- **역할**: API Gateway 요청 처리
- **기능**: 인증, 이미지 목록, 업로드/다운로드 URL 생성
- **런타임**: Python 3.11

### image-processor/
- **역할**: 이미지 워터마크 처리
- **기능**: SQS 메시지 처리, 이미지 변환, 워터마크 적용
- **런타임**: Python 3.11

### edge-auth/
- **역할**: CloudFront Lambda@Edge 인증
- **기능**: 엣지에서 사용자 권한 검증
- **런타임**: Node.js 18.x

### secret-rotation/
- **역할**: Secrets Manager 자동 로테이션
- **기능**: 커스텀 헤더 값 자동 갱신
- **런타임**: Python 3.11

## 🚀 함수 배포

각 함수 디렉토리에 소스 코드를 작성한 후:

```bash
# 자동으로 ZIP 파일 생성 및 배포
terraform apply
```

## 📦 의존성 관리

공통 의존성은 `../lambda-layers/common/` 에 배치하여 Layer로 활용합니다.

## 🔧 개발 가이드

각 함수는 다음 구조를 따릅니다:

```
function-name/
├── index.py (또는 index.js)
├── requirements.txt (Python만)
├── tests/
└── README.md
```
