# 🚀 Despliegue de un Microservicio Python (FastAPI) en un Subpath con NGINX

Este documento describe cómo desplegar un microservicio Python (FastAPI) en:

* 📁 Directorio: `/opt/apps/mi-servicio/backend`
* 🌐 URL: `https://midominio.com/apps/mi-servicio/`

---

# 📦 1. Estructura del proyecto

Ejemplo:

```
/opt/apps/mi-servicio/backend
├── app/
│   └── main.py
├── venv/
├── requirements.txt
└── .env
```

---

# 🐍 2. Crear entorno virtual

```bash
cd /opt/apps/mi-servicio/backend
python3 -m venv venv
source venv/bin/activate
```

---

# 📥 3. Instalar dependencias

```bash
pip install -r requirements.txt
```

---

# 🧪 4. Probar localmente

```bash
uvicorn app.main:app --host 0.0.0.0 --port 8000
```

Probar en navegador:

```
http://TU_IP:8000/docs
```

---

# ⚙️ 5. Configurar FastAPI para subruta

En `main.py`:

```python
from fastapi import FastAPI

app = FastAPI(root_path="/apps/mi-servicio")
```

---

# 🔧 6. Crear servicio systemd

```bash
sudo nano /etc/systemd/system/mi-servicio.service
```

Contenido:

```ini
[Unit]
Description=FastAPI Microservicio
After=network.target

[Service]
User=root
WorkingDirectory=/opt/apps/mi-servicio/backend
EnvironmentFile=/opt/apps/mi-servicio/backend/.env
ExecStart=/opt/apps/mi-servicio/backend/venv/bin/uvicorn app.main:app --host 0.0.0.0 --port 8000
Restart=always

[Install]
WantedBy=multi-user.target
```

---

# 🔄 7. Activar servicio

```bash
sudo systemctl daemon-reload
sudo systemctl enable mi-servicio
sudo systemctl start mi-servicio
```

Ver estado:

```bash
sudo systemctl status mi-servicio
```

---

# 🌐 8. Configurar NGINX

Editar:

```bash
sudo nano /etc/nginx/sites-available/midominio.com
```

Agregar dentro de `server {}`:

```nginx
location /apps/mi-servicio/ {
    proxy_pass http://127.0.0.1:8000/;

    proxy_set_header Host $host;
    proxy_set_header X-Real-IP $remote_addr;
    proxy_set_header X-Forwarded-For $proxy_add_x_forwarded_for;
}
```

---

# 🔁 9. Reiniciar NGINX

```bash
sudo nginx -t
sudo systemctl restart nginx
```

---

# 🧪 10. Probar despliegue

Abrir:

```
https://midominio.com/apps/mi-servicio/docs
```

---

# 🔄 11. Actualizar el servicio

```bash
cd /opt/apps/mi-servicio/backend
git pull
source venv/bin/activate
pip install -r requirements.txt
sudo systemctl restart mi-servicio
```

---

# 📜 12. Ver logs

```bash
journalctl -u mi-servicio -f
```

---

# 🚨 Problemas comunes

### ❌ 404 en `/docs`

→ Falta `root_path` en FastAPI

---

### ❌ Error de importación

→ Ruta incorrecta en `uvicorn`

---

### ❌ Variables `.env` no aplican

→ Falta `EnvironmentFile` en systemd

---

### ❌ No carga detrás de subruta

→ `proxy_pass` mal configurado (falta `/` al final)

---

# ✅ Buenas prácticas

* Usar entorno virtual (`venv`)
* No ejecutar como root (crear usuario dedicado)
* Usar `gunicorn` en producción
* Separar logs
* Versionar `.env` con cuidado

---

# 🧠 Ejemplo con Gunicorn (opcional)

```bash
pip install gunicorn
```

```ini
ExecStart=/opt/apps/mi-servicio/backend/venv/bin/gunicorn \
  -w 4 \
  -k uvicorn.workers.UvicornWorker \
  app.main:app \
  -b 0.0.0.0:8000
```

---

# 🎯 Resultado final

Tu microservicio quedará disponible en:

```
https://midominio.com/apps/mi-servicio/
```

---

# 🔥 Fin
