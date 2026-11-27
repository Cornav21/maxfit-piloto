========================================================================
MAXFIT FASE 2 — GUÍA DE DESPLIEGUE PILOTO ($0 MXN)
Supabase (Base de Datos + Login) + Netlify Functions (Gemini sin API Key)
========================================================================

IMPORTANTE: NO borres ni sobrescribas tu enlace personal actual de MaxFit.
Este paquete va en un SEGUNDO sitio de Netlify (ej. maxfit-piloto.netlify.app)
para probar con Javi, Andrés, Danno, Juan Pablo y el 4to alumno sin riesgo.

------------------------------------------------------------------------
PASO 1: CREAR BASE DE DATOS GRATIS EN SUPABASE (3 minutos)
------------------------------------------------------------------------
1. Entra a https://supabase.com -> Start your project (inicia sesión con Google).
2. Crea un proyecto nuevo llamado "MaxFit-Piloto" (región US West o East, plan Free).
3. En el menú izquierdo entra a: SQL Editor -> New query.
4. Abre el archivo "supabase_schema.sql" de esta carpeta, copia TODO y dale RUN.
5. Para pruebas rápidas sin esperar correos de verificación:
   Ve a Authentication -> Providers -> Email -> desactiva "Confirm email" -> Save.
6. Copia tus 2 llaves públicas en Project Settings -> API:
   - Project URL (https://xxxxx.supabase.co)
   - anon public key (eyJhbGci...)

------------------------------------------------------------------------
PASO 2: PEGAR TUS 2 LLAVES EN config.js (30 segundos)
------------------------------------------------------------------------
1. Abre "config.js" con TextEdit (texto sin formato) o tu editor favorito.
2. Reemplaza 'PEGA_AQUI_TU_SUPABASE_URL' y 'PEGA_AQUI_TU_SUPABASE_ANON_KEY'
   por los valores del Paso 1 y guarda.

------------------------------------------------------------------------
PASO 3: SUBIR A GITHUB + NETLIFY PARA ACTIVAR LA FUNCIÓN DE IA (4 minutos)
------------------------------------------------------------------------
* Nota clave: Para que funcione la función oculta de Gemini (netlify/functions/ai-coach.js),
  Netlify necesita conectarse a un repositorio de GitHub (el arrastre manual no activa Functions).

1. Entra a https://github.com (gratis) -> New repository -> llámalo "maxfit-piloto"
   y márcalo como PRIVATE -> Create repository.
2. En el repositorio nuevo, da clic en "uploading an existing file" y sube
   toda la estructura de esta carpeta:
   - index.html
   - config.js
   - netlify.toml
   - netlify/functions/ai-coach.js
   (asegúrate de conservar la subcarpeta netlify/functions/).
3. Entra a https://app.netlify.com -> Add new site -> Import an existing project
   -> GitHub -> elige "maxfit-piloto" -> Deploy site.
4. En Netlify entra a: Site configuration -> Environment variables -> Add variable,
   y agrega estas 3 variables ocultas:
   - GEMINI_API_KEY     = tu llave maestra de Google AI Studio
   - SUPABASE_URL       = tu Project URL de Supabase
   - SUPABASE_ANON_KEY  = tu anon public key de Supabase
5. Ve a Deploys -> Trigger deploy -> Deploy site (para que tome las variables).

------------------------------------------------------------------------
PASO 4: ACTIVAR LOS 6 PERFILES DEL PILOTO (2 minutos)
------------------------------------------------------------------------
1. Abre tu nuevo enlace (ej. maxfit-piloto.netlify.app) y crea las cuentas de:
   - Javi (Coach)
   - Andrés (Coach)
   - Max (tú) y Danno (alumnos de Javi)
   - Juan Pablo y el 4to alumno (alumnos de Andrés)
2. Regresa a Supabase -> SQL Editor, pega las 3 consultas que vienen comentadas
   al final de "supabase_schema.sql" con los correos reales y dale RUN.
3. Inicia sesión con tu cuenta de Max -> Ajustes (⚙) ->
   "Subir mi historial 2026 local a la nube" para migrar tus 9 rutinas y 10 mediciones.

¡Listo! Desde ese momento:
- Nadie vuelve a escribir una API Key.
- Cada usuario guarda sesiones incluso sin señal (cola offline-first).
- Javi y Andrés tienen el Panel Coach arriba para ver el Progreso de cada alumno
  y alternarlos con un toque entre Modo Especializado y Modo Express.
