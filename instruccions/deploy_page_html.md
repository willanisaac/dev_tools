# 🌐 Despliegue de un archivo `index.html` en una URL específica con NGINX

Este documento describe cómo servir un archivo HTML estático desde un directorio específico en una subruta de un dominio.

---

# 🎯 Objetivo

* 📁 Directorio: `/opt/apps/mi-frontend/`
* 📄 Archivo: `index.html`
* 🌐 URL: `https://midominio.com/mi-app/`

---

# 📦 1. Estructura del proyecto

```id="9k1l2p"
/opt/apps/mi-frontend/
├── index.html
├── styles.css
├── script.js
└── assets/
```

---

# 🔐 2. Permisos (IMPORTANTE)

Asegurar que NGINX pueda leer los archivos:

```bash id="2x7fqd"
sudo chmod -R 755 /opt/apps/mi-frontend
sudo chown -R www-data:www-data /opt/apps/mi-frontend
```

---

# ⚙️ 3. Configurar NGINX

Editar el archivo del sitio:

```bash id="7p3dka"
sudo nano /etc/nginx/sites-available/midominio.com
```

Agregar dentro del bloque `server {}`:

```nginx id="4m8h1c"
# Redirección para evitar problemas sin slash
location = /mi-app {
    return 301 /mi-app/;
}

# Servir contenido estático
location /mi-app/ {
    alias /opt/apps/mi-frontend/;
    index index.html;
}
```

---

# 🔄 4. Reiniciar NGINX

```bash id="5d9slt"
sudo nginx -t
sudo systemctl restart nginx
```

---

# 🧪 5. Probar en navegador

Abrir:

```id="8h2v1n"
https://midominio.com/mi-app/
```

---

# ⚠️ 6. Soporte para SPA (Angular / React / Vue)

Si tu `index.html` usa rutas internas (Single Page Application), agrega:

```nginx id="6q3wzb"
location /mi-app/ {
    alias /opt/apps/mi-frontend/;
    index index.html;
    try_files $uri $uri/ /mi-app/index.html;
}
```

---

# 🧠 7. Manejo de rutas relativas

## ✔ Correcto

```html id="q7m2xk"
<link rel="stylesheet" href="./styles.css">
<script src="./script.js"></script>
```

## ❌ Incorrecto

```html id="3v9zlp"
<link rel="stylesheet" href="/styles.css">
<script src="/script.js"></script>
```

👉 Las rutas absolutas (`/`) rompen cuando usas subrutas.

---

# 🖼️ 8. Archivos estáticos (imágenes, fonts, etc.)

Ubicar dentro del mismo directorio:

```id="1y8zbn"
/opt/apps/mi-frontend/assets/logo.png
```

Referenciar:

```html id="4k6r2f"
<img src="./assets/logo.png">
```

---

# 🚨 Problemas comunes

### ❌ 404 Not Found

→ Ruta incorrecta o archivo no existe

---

### ❌ 403 Forbidden

→ Problemas de permisos

---

### ❌ CSS o JS no cargan

→ Uso de rutas absolutas (`/archivo.js`)

---

### ❌ Pantalla en blanco

→ Error en JavaScript (ver consola F12)

---

# 🔍 9. Logs para debugging

```bash id="9z2v1x"
sudo tail -f /var/log/nginx/error.log
```

---

# 🔥 Resumen

* Usar `alias` para subrutas
* Siempre agregar redirección con `/`
* Evitar rutas absolutas en HTML
* Usar `try_files` si es SPA

---

# 🎯 Resultado final

Tu aplicación estará disponible en:

```id="6p4xzt"
https://midominio.com/mi-app/
```

---

# 🚀 Fin
