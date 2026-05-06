CobrarApp MVP

Este proyecto automatiza el registro de pagos enviados por Yape o Plin mediante capturas en un grupo de WhatsApp. El sistema recibe la imagen, extrae la información con OCR, registra el pago en Excel y responde automáticamente en el grupo confirmando el estado.

Stack: WPPConnect → n8n → FastAPI (Python) → Excel .xlsx

Grupo de WhatsApp
      │
      ▼
 WPPConnect  (puente con WhatsApp Web)
      │  POST /whatsapp/n8n-bridge
      ▼
     n8n  (orquestación del flujo)
      │  POST /whatsapp/procesar-evento 
      ▼
  FastAPI OCR  (pytesseract + OpenCV)
      │
      ├──▶ pagos/pagos.xlsx   (registro de pagos)
      └──▶ pagos/reporte.xlsx (reporte diario con totales)
      │
      ▼
 WPPConnect → Grupo WhatsApp (respuesta automática)

 Requisitos
Docker y Docker Compose
Un WhatsApp activo para escanear el QR de WPPConnect
Configuración inicial
1. Variables de entorno

Copia el archivo base:
cp .env.example .env

Luego edita .env:

N8N_BASIC_AUTH_USER=admin
N8N_BASIC_AUTH_PASSWORD=change_me
PAYMENTS_XLSX_PATH=/app/pagos/pagos.xlsx

WPPCONNECT_BASE_URL=http://wppconnect:21465
WPPCONNECT_SESSION=cobrapp
WPPCONNECT_SECRET_KEY=replace_with_your_secret_key
WPPCONNECT_TOKEN=replace_with_wppconnect_bearer_token

WHATSAPP_GROUP_ID=120363000000000000@g.us

2. Levantar el sistema
docker compose up --build
3. Generar token de WPPConnect
WPPCONNECT_SECRET_KEY='TU_SECRET_KEY' ./scripts/generate-wppconnect-token.sh

O manualmente:

curl -X POST http://localhost:21465/api/cobrapp/TU_SECRET_KEY/generate-token

Copia el token y colócalo en .env:

WPPCONNECT_TOKEN='$2b$10$...'
4. Vincular WhatsApp

Abre:

http://localhost:21465

Escanea el QR con el teléfono que está dentro del grupo de WhatsApp.

5. Configurar webhook

En WPPConnect, apunta el webhook a:

http://python-api:8000/whatsapp/n8n-bridge

Si quieres que también procese mensajes enviados por tu propio número, activa:

WPP_WEBHOOK_ON_SELF_MESSAGE=true
6. Importar workflow en n8n

Entra a:

http://localhost:5678

Importa:

n8n/cobrapp-whatsapp-wppconnect-workflow.json

Luego actívalo. Puedes probar ejecuciones manuales con Execute workflow.

7. Prueba del sistema

Envía una captura de Yape o Plin al grupo. El bot debería responder algo como:

Tu Yape fue validado por S/. 17.50 de Zair Tri. Operación 15994719.

Si ya estaba registrado:

Ese Yape de S/. 17.50 ya fue registrado anteriormente. Operación 15994719.
Archivos Excel
pagos/pagos.xlsx (registro principal)

Se genera automáticamente.

Columna	Descripción
Fecha	Día del pago
Hora	Hora del registro
Nombre	Persona que pagó
Monto (S/.)	Monto en soles
Tipo	Yape o Plin
N° Operación	Código único
Estado	Registrado / Duplicado / Inválido

Incluye formato visual (cabecera azul, colores por estado, moneda y fila congelada superior).

pagos/reporte.xlsx (resumen diario)

Una fila por día con acumulados automáticos:

Columna	Descripción
Fecha	Día
Total recaudado	Suma general del día
Yape	Total por Yape
Plin	Total por Plin
Cantidad de pagos	Número de registros
Duplicados	Capturas repetidas

Incluye fila final TOTAL con fórmulas automáticas.

Descarga:

GET /reporte/excel
API endpoints
Método	Ruta	Descripción
GET	/health	Estado del sistema
POST	/whatsapp/procesar-evento	Procesa eventos de WhatsApp
POST	/whatsapp/n8n-bridge	Puente WPPConnect → n8n
POST	/procesar-imagen	OCR de capturas
POST	/registrar-pago	Registro manual
GET	/pagos	Lista de pagos
GET	/reporte	Resumen diario en JSON
GET	/reporte/excel	Descarga Excel
GET	/	Frontend local
Detección de duplicados

Un pago se considera duplicado si ya existe otro con la misma combinación de:

tipo (Yape/Plin)
número de operación
monto

En ese caso no se vuelve a registrar como nuevo.

Desarrollo local
cd python-api
python -m venv .venv
source .venv/bin/activate
pip install -r requirements.txt

export PAYMENTS_XLSX_PATH="$(pwd)/../pagos/pagos.xlsx"

uvicorn app.main:app --reload
Tests
pytest

(28 tests incluidos)

Workflows disponibles
Archivo	Uso
cobrapp-whatsapp-wppconnect-workflow.json	Flujo principal con WhatsApp
cobrapp-webhook-upload-workflow.json	Pruebas vía web o webhook
cobrapp-telegram-workflow.json	Alternativa con Telegram