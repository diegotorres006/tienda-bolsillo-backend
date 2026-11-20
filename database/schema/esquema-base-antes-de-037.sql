--
-- PostgreSQL database dump
--

\restrict w6eANXjcpEAPmNXhl1XhVfqR3WPEzkvjxM5XfHKJ2Ka4cm0QteZoQeC8pqvXc8Y

-- Dumped from database version 17.12 (Debian 17.12-1.pgdg13+1)
-- Dumped by pg_dump version 17.12 (Debian 17.12-1.pgdg13+1)

SET statement_timeout = 0;
SET lock_timeout = 0;
SET idle_in_transaction_session_timeout = 0;
SET transaction_timeout = 0;
SET client_encoding = 'UTF8';
SET standard_conforming_strings = on;
SELECT pg_catalog.set_config('search_path', '', false);
SET check_function_bodies = false;
SET xmloption = content;
SET client_min_messages = warning;
SET row_security = off;

--
-- Name: uuid-ossp; Type: EXTENSION; Schema: -; Owner: -
--

CREATE EXTENSION IF NOT EXISTS "uuid-ossp" WITH SCHEMA public;


--
-- Name: aspecto_calificacion; Type: TYPE; Schema: public; Owner: -
--

CREATE TYPE public.aspecto_calificacion AS ENUM (
    'METODOS_PAGO',
    'METODOS_ENTREGA',
    'EXPERIENCIA_GENERAL'
);


--
-- Name: estado_entrega_enum; Type: TYPE; Schema: public; Owner: -
--

CREATE TYPE public.estado_entrega_enum AS ENUM (
    'PENDIENTE_PREPARACION',
    'EN_PREPARACION',
    'LISTO_PARA_RETIRO',
    'EN_CAMINO',
    'INCIDENCIA',
    'COMPLETADA',
    'CANCELADA'
);


--
-- Name: estado_enum; Type: TYPE; Schema: public; Owner: -
--

CREATE TYPE public.estado_enum AS ENUM (
    'ACTIVO',
    'INACTIVO',
    'PENDIENTE',
    'VERIFICADO',
    'BLOQUEADO',
    'ACEPTADA',
    'CERRADO',
    'EN_PROCESO',
    'COMPLETADA'
);


--
-- Name: estado_llamada; Type: TYPE; Schema: public; Owner: -
--

CREATE TYPE public.estado_llamada AS ENUM (
    'calling',
    'ringing',
    'connecting',
    'active',
    'rejected',
    'timeout',
    'ended'
);


--
-- Name: estado_orden; Type: TYPE; Schema: public; Owner: -
--

CREATE TYPE public.estado_orden AS ENUM (
    'PENDIENTE_PAGO',
    'PAGADA',
    'EN_PREPARACION',
    'EN_CAMINO',
    'ENTREGADA',
    'COMPLETADA',
    'CANCELADA'
);


--
-- Name: estado_solicitud_enum; Type: TYPE; Schema: public; Owner: -
--

CREATE TYPE public.estado_solicitud_enum AS ENUM (
    'PENDIENTE',
    'APROBADO',
    'RECHAZADO'
);


--
-- Name: estado_suscripcion_enum; Type: TYPE; Schema: public; Owner: -
--

CREATE TYPE public.estado_suscripcion_enum AS ENUM (
    'ACTIVA',
    'SUSPENDIDA',
    'CANCELADA',
    'VENCIDA'
);


--
-- Name: estado_transaccion_enum; Type: TYPE; Schema: public; Owner: -
--

CREATE TYPE public.estado_transaccion_enum AS ENUM (
    'PENDIENTE',
    'PAGADO',
    'VERIFICADO',
    'COMPLETADO',
    'CANCELADO',
    'DISPUTADO'
);


--
-- Name: estadoenum; Type: TYPE; Schema: public; Owner: -
--

CREATE TYPE public.estadoenum AS ENUM (
    'ACTIVO',
    'INACTIVO',
    'PENDIENTE',
    'VERIFICADO',
    'BLOQUEADO',
    'ACEPTADA'
);


--
-- Name: metodo_pago_enum; Type: TYPE; Schema: public; Owner: -
--

CREATE TYPE public.metodo_pago_enum AS ENUM (
    'TARJETA_CREDITO',
    'TARJETA_DEBITO',
    'DEUNA',
    'TRANSFERENCIA',
    'CONTRAENTREGA'
);


--
-- Name: rol_usuario_enum; Type: TYPE; Schema: public; Owner: -
--

CREATE TYPE public.rol_usuario_enum AS ENUM (
    'CLIENTE_FINAL',
    'PROVEEDOR',
    'PARTNER',
    'ADMINISTRADOR'
);


--
-- Name: rolusuarioenum; Type: TYPE; Schema: public; Owner: -
--

CREATE TYPE public.rolusuarioenum AS ENUM (
    'CLIENTE_FINAL',
    'PROVEEDOR',
    'PARTNER',
    'ADMINISTRADOR'
);


--
-- Name: sexo_enum; Type: TYPE; Schema: public; Owner: -
--

CREATE TYPE public.sexo_enum AS ENUM (
    'M',
    'F',
    'O'
);


--
-- Name: sexoenum; Type: TYPE; Schema: public; Owner: -
--

CREATE TYPE public.sexoenum AS ENUM (
    'M',
    'F',
    'O'
);


--
-- Name: tipo_cuenta_enum; Type: TYPE; Schema: public; Owner: -
--

CREATE TYPE public.tipo_cuenta_enum AS ENUM (
    'CORRIENTE',
    'AHORROS'
);


--
-- Name: tipo_direccion_enum; Type: TYPE; Schema: public; Owner: -
--

CREATE TYPE public.tipo_direccion_enum AS ENUM (
    'DOMICILIO_SRI',
    'ENTREGA',
    'LOCAL_PRINCIPAL',
    'LOCAL_SUCURSAL'
);


--
-- Name: tipo_documento_enum; Type: TYPE; Schema: public; Owner: -
--

CREATE TYPE public.tipo_documento_enum AS ENUM (
    'CERT_SRI',
    'CERT_BANCARIO',
    'REF_COMERCIAL',
    'COPIA_CEDULA',
    'RUC_DOC',
    'CONTRATO_SERVICIOS'
);


--
-- Name: tipo_entrega_enum; Type: TYPE; Schema: public; Owner: -
--

CREATE TYPE public.tipo_entrega_enum AS ENUM (
    'EN_LOCAL',
    'COURIER',
    'PROPIO'
);


--
-- Name: tipo_entrega_oferta_enum; Type: TYPE; Schema: public; Owner: -
--

CREATE TYPE public.tipo_entrega_oferta_enum AS ENUM (
    'RETIRO_TIENDA',
    'ENVIO_DOMICILIO'
);


--
-- Name: tipo_local_enum; Type: TYPE; Schema: public; Owner: -
--

CREATE TYPE public.tipo_local_enum AS ENUM (
    'MATRIZ',
    'SUCURSAL'
);


--
-- Name: tipo_persona_enum; Type: TYPE; Schema: public; Owner: -
--

CREATE TYPE public.tipo_persona_enum AS ENUM (
    'J',
    'N',
    'E',
    'CF'
);


--
-- Name: tipo_plan_enum; Type: TYPE; Schema: public; Owner: -
--

CREATE TYPE public.tipo_plan_enum AS ENUM (
    'FREEMIUM_90_DIAS',
    'MENSUAL',
    'ANUAL'
);


--
-- Name: tipo_solicitud_enum; Type: TYPE; Schema: public; Owner: -
--

CREATE TYPE public.tipo_solicitud_enum AS ENUM (
    'PRODUCTO',
    'SERVICIO',
    'PRODUCTO_Y_SERVICIO',
    'OTRO'
);


--
-- Name: tipo_telefono_enum; Type: TYPE; Schema: public; Owner: -
--

CREATE TYPE public.tipo_telefono_enum AS ENUM (
    'PRINCIPAL',
    'SECUNDARIO',
    'LOCAL',
    'PERSONAL'
);


--
-- Name: tipodireccionenum; Type: TYPE; Schema: public; Owner: -
--

CREATE TYPE public.tipodireccionenum AS ENUM (
    'DOMICILIO_SRI',
    'ENTREGA',
    'LOCAL_PRINCIPAL',
    'LOCAL_SUCURSAL'
);


--
-- Name: tipodocumentoenum; Type: TYPE; Schema: public; Owner: -
--

CREATE TYPE public.tipodocumentoenum AS ENUM (
    'CERT_SRI',
    'CERT_BANCARIO',
    'REF_COMERCIAL',
    'COPIA_CEDULA',
    'RUC_DOC',
    'CONTRATO_SERVICIOS'
);


--
-- Name: tipolocalenum; Type: TYPE; Schema: public; Owner: -
--

CREATE TYPE public.tipolocalenum AS ENUM (
    'MATRIZ',
    'SUCURSAL'
);


--
-- Name: tipopersonaenum; Type: TYPE; Schema: public; Owner: -
--

CREATE TYPE public.tipopersonaenum AS ENUM (
    'J',
    'N',
    'E',
    'CF'
);


--
-- Name: tipos_identificacion_enum; Type: TYPE; Schema: public; Owner: -
--

CREATE TYPE public.tipos_identificacion_enum AS ENUM (
    'CEDULA',
    'RUC',
    'PASAPORTE'
);


--
-- Name: tiposidentificacionenum; Type: TYPE; Schema: public; Owner: -
--

CREATE TYPE public.tiposidentificacionenum AS ENUM (
    'CEDULA',
    'RUC',
    'PASAPORTE'
);


--
-- Name: tipotelefonoenum; Type: TYPE; Schema: public; Owner: -
--

CREATE TYPE public.tipotelefonoenum AS ENUM (
    'PRINCIPAL',
    'SECUNDARIO',
    'LOCAL',
    'PERSONAL'
);


--
-- Name: fn_agregar_sufijo_ruc(); Type: FUNCTION; Schema: public; Owner: -
--

CREATE FUNCTION public.fn_agregar_sufijo_ruc() RETURNS trigger
    LANGUAGE plpgsql
    AS $$
BEGIN
  -- Verificamos si el RUC ingresado no es NULL
  IF NEW.ruc IS NOT NULL THEN

    -- Verificamos:
    -- 1. Que NO termine ya en '001'.
    -- 2. Que la longitud actual permita agregar 3 caracteres sin romper el límite de VARCHAR(13).
    --    (Generalmente esto convierte una Cédula de 10 dígitos en un RUC).
    IF RIGHT(NEW.ruc, 3) <> '001' AND LENGTH(NEW.ruc) <= 10 THEN
      NEW.ruc := NEW.ruc || '001';
    END IF;

  END IF;

  RETURN NEW;
END;
$$;


SET default_table_access_method = heap;

--
-- Name: bancos; Type: TABLE; Schema: public; Owner: -
--

CREATE TABLE public.bancos (
    id integer NOT NULL,
    nombre_banco character varying(150) NOT NULL,
    codigo_banco character varying(20),
    estado public.estado_enum DEFAULT 'ACTIVO'::public.estado_enum,
    created_at timestamp without time zone DEFAULT now(),
    updated_at timestamp without time zone DEFAULT now()
);


--
-- Name: bancos_id_seq; Type: SEQUENCE; Schema: public; Owner: -
--

CREATE SEQUENCE public.bancos_id_seq
    AS integer
    START WITH 1
    INCREMENT BY 1
    NO MINVALUE
    NO MAXVALUE
    CACHE 1;


--
-- Name: bancos_id_seq; Type: SEQUENCE OWNED BY; Schema: public; Owner: -
--

ALTER SEQUENCE public.bancos_id_seq OWNED BY public.bancos.id;


--
-- Name: calificaciones; Type: TABLE; Schema: public; Owner: -
--

CREATE TABLE public.calificaciones (
    id integer NOT NULL,
    evaluador_id integer NOT NULL,
    evaluado_id integer NOT NULL,
    transaccion_id integer,
    puntuacion integer NOT NULL,
    comentario text,
    created_at timestamp without time zone DEFAULT now(),
    updated_at timestamp without time zone DEFAULT now()
);


--
-- Name: calificaciones_app; Type: TABLE; Schema: public; Owner: -
--

CREATE TABLE public.calificaciones_app (
    id integer NOT NULL,
    usuario_id integer NOT NULL,
    transaccion_id integer,
    puntuacion integer NOT NULL,
    comentario text,
    aspecto_evaluado public.aspecto_calificacion DEFAULT 'EXPERIENCIA_GENERAL'::public.aspecto_calificacion,
    created_at timestamp without time zone DEFAULT now()
);


--
-- Name: calificaciones_app_id_seq; Type: SEQUENCE; Schema: public; Owner: -
--

CREATE SEQUENCE public.calificaciones_app_id_seq
    AS integer
    START WITH 1
    INCREMENT BY 1
    NO MINVALUE
    NO MAXVALUE
    CACHE 1;


--
-- Name: calificaciones_app_id_seq; Type: SEQUENCE OWNED BY; Schema: public; Owner: -
--

ALTER SEQUENCE public.calificaciones_app_id_seq OWNED BY public.calificaciones_app.id;


--
-- Name: calificaciones_id_seq; Type: SEQUENCE; Schema: public; Owner: -
--

CREATE SEQUENCE public.calificaciones_id_seq
    AS integer
    START WITH 1
    INCREMENT BY 1
    NO MINVALUE
    NO MAXVALUE
    CACHE 1;


--
-- Name: calificaciones_id_seq; Type: SEQUENCE OWNED BY; Schema: public; Owner: -
--

ALTER SEQUENCE public.calificaciones_id_seq OWNED BY public.calificaciones.id;


--
-- Name: cantones; Type: TABLE; Schema: public; Owner: -
--

CREATE TABLE public.cantones (
    id integer NOT NULL,
    provincia_id integer NOT NULL,
    nombre character varying(50) NOT NULL,
    estado public.estado_enum DEFAULT 'ACTIVO'::public.estado_enum,
    created_at timestamp without time zone DEFAULT now(),
    updated_at timestamp without time zone DEFAULT now()
);


--
-- Name: cantones_id_seq; Type: SEQUENCE; Schema: public; Owner: -
--

CREATE SEQUENCE public.cantones_id_seq
    AS integer
    START WITH 1
    INCREMENT BY 1
    NO MINVALUE
    NO MAXVALUE
    CACHE 1;


--
-- Name: cantones_id_seq; Type: SEQUENCE OWNED BY; Schema: public; Owner: -
--

ALTER SEQUENCE public.cantones_id_seq OWNED BY public.cantones.id;


--
-- Name: categorias; Type: TABLE; Schema: public; Owner: -
--

CREATE TABLE public.categorias (
    id integer NOT NULL,
    sector_id integer NOT NULL,
    nombre character varying(120) NOT NULL,
    descripcion text,
    estado character varying(20) DEFAULT 'ACTIVO'::character varying NOT NULL,
    created_at timestamp without time zone DEFAULT now() NOT NULL,
    updated_at timestamp without time zone DEFAULT now() NOT NULL,
    orden integer DEFAULT 999 NOT NULL
);


--
-- Name: categorias_id_seq; Type: SEQUENCE; Schema: public; Owner: -
--

CREATE SEQUENCE public.categorias_id_seq
    AS integer
    START WITH 1
    INCREMENT BY 1
    NO MINVALUE
    NO MAXVALUE
    CACHE 1;


--
-- Name: categorias_id_seq; Type: SEQUENCE OWNED BY; Schema: public; Owner: -
--

ALTER SEQUENCE public.categorias_id_seq OWNED BY public.categorias.id;


--
-- Name: clientes; Type: TABLE; Schema: public; Owner: -
--

CREATE TABLE public.clientes (
    id integer NOT NULL,
    usuario_id integer NOT NULL,
    tipo_persona public.tipo_persona_enum NOT NULL,
    es_extranjero boolean DEFAULT false,
    tipo_identificacion public.tipos_identificacion_enum NOT NULL,
    numero_identificacion character varying(20) NOT NULL,
    codigo_cliente character varying(20) NOT NULL,
    primer_nombre character varying(30),
    segundo_nombre character varying(30),
    apellido_paterno character varying(30),
    apellido_materno character varying(30),
    fecha_nacimiento date,
    fecha_constitucion date,
    sexo public.sexo_enum,
    edad integer,
    estado public.estado_enum DEFAULT 'ACTIVO'::public.estado_enum,
    created_at timestamp without time zone DEFAULT now(),
    updated_at timestamp without time zone DEFAULT now(),
    foto_perfil_id uuid
);


--
-- Name: clientes_direcciones; Type: TABLE; Schema: public; Owner: -
--

CREATE TABLE public.clientes_direcciones (
    id integer NOT NULL,
    cliente_id integer NOT NULL,
    provincia_id integer NOT NULL,
    canton_id integer NOT NULL,
    parroquia_id integer NOT NULL,
    calle_principal character varying(150) NOT NULL,
    calle_secundaria character varying(150) NOT NULL,
    numero_casa character varying(20) NOT NULL,
    referencia text NOT NULL,
    es_principal boolean DEFAULT false NOT NULL,
    created_at timestamp without time zone DEFAULT now() NOT NULL,
    updated_at timestamp without time zone DEFAULT now() NOT NULL
);


--
-- Name: clientes_direcciones_id_seq; Type: SEQUENCE; Schema: public; Owner: -
--

ALTER TABLE public.clientes_direcciones ALTER COLUMN id ADD GENERATED BY DEFAULT AS IDENTITY (
    SEQUENCE NAME public.clientes_direcciones_id_seq
    START WITH 1
    INCREMENT BY 1
    NO MINVALUE
    NO MAXVALUE
    CACHE 1
);


--
-- Name: clientes_id_seq; Type: SEQUENCE; Schema: public; Owner: -
--

CREATE SEQUENCE public.clientes_id_seq
    AS integer
    START WITH 1
    INCREMENT BY 1
    NO MINVALUE
    NO MAXVALUE
    CACHE 1;


--
-- Name: clientes_id_seq; Type: SEQUENCE OWNED BY; Schema: public; Owner: -
--

ALTER SEQUENCE public.clientes_id_seq OWNED BY public.clientes.id;


--
-- Name: conversaciones; Type: TABLE; Schema: public; Owner: -
--

CREATE TABLE public.conversaciones (
    id bigint NOT NULL,
    oferta_id integer NOT NULL,
    cliente_id integer NOT NULL,
    proveedor_id integer NOT NULL,
    estado character varying(20) DEFAULT 'ACTIVA'::character varying NOT NULL,
    iniciada_por_cliente boolean DEFAULT false NOT NULL,
    created_at timestamp with time zone DEFAULT now() NOT NULL,
    updated_at timestamp with time zone DEFAULT now() NOT NULL,
    archivado_at timestamp with time zone,
    CONSTRAINT chk_conversacion_estado CHECK (((estado)::text = ANY (ARRAY[('ACTIVA'::character varying)::text, ('BLOQUEADA'::character varying)::text, ('ARCHIVADA'::character varying)::text]))),
    CONSTRAINT conversaciones_estado_check CHECK (((estado)::text = ANY (ARRAY[('ACTIVA'::character varying)::text, ('BLOQUEADA'::character varying)::text])))
);


--
-- Name: conversaciones_id_seq; Type: SEQUENCE; Schema: public; Owner: -
--

CREATE SEQUENCE public.conversaciones_id_seq
    START WITH 1
    INCREMENT BY 1
    NO MINVALUE
    NO MAXVALUE
    CACHE 1;


--
-- Name: conversaciones_id_seq; Type: SEQUENCE OWNED BY; Schema: public; Owner: -
--

ALTER SEQUENCE public.conversaciones_id_seq OWNED BY public.conversaciones.id;


--
-- Name: cuentas; Type: TABLE; Schema: public; Owner: -
--

CREATE TABLE public.cuentas (
    id integer NOT NULL,
    banco_id integer NOT NULL,
    usuario_id integer NOT NULL,
    numero_cuenta character varying(30) NOT NULL,
    tipo_cuenta public.tipo_cuenta_enum NOT NULL,
    estado public.estado_enum DEFAULT 'ACTIVO'::public.estado_enum,
    created_at timestamp without time zone DEFAULT now(),
    updated_at timestamp without time zone DEFAULT now(),
    nombre_titular character varying(200) DEFAULT ''::character varying NOT NULL,
    ci_ruc character varying(20) DEFAULT ''::character varying NOT NULL,
    email character varying(254)
);


--
-- Name: cuentas_id_seq; Type: SEQUENCE; Schema: public; Owner: -
--

CREATE SEQUENCE public.cuentas_id_seq
    AS integer
    START WITH 1
    INCREMENT BY 1
    NO MINVALUE
    NO MAXVALUE
    CACHE 1;


--
-- Name: cuentas_id_seq; Type: SEQUENCE OWNED BY; Schema: public; Owner: -
--

ALTER SEQUENCE public.cuentas_id_seq OWNED BY public.cuentas.id;


--
-- Name: detalles_oferta; Type: TABLE; Schema: public; Owner: -
--

CREATE TABLE public.detalles_oferta (
    id integer NOT NULL,
    oferta_id integer NOT NULL,
    nombre_producto character varying(30),
    descripcion_producto text,
    precio_unitario numeric(10,4),
    cantidad integer,
    subtotal_linea numeric(10,4),
    CONSTRAINT chk_detalles_oferta_descripcion_len CHECK (((descripcion_producto IS NULL) OR (char_length(descripcion_producto) <= 50)))
);


--
-- Name: detalles_oferta_id_seq; Type: SEQUENCE; Schema: public; Owner: -
--

CREATE SEQUENCE public.detalles_oferta_id_seq
    AS integer
    START WITH 1
    INCREMENT BY 1
    NO MINVALUE
    NO MAXVALUE
    CACHE 1;


--
-- Name: detalles_oferta_id_seq; Type: SEQUENCE OWNED BY; Schema: public; Owner: -
--

ALTER SEQUENCE public.detalles_oferta_id_seq OWNED BY public.detalles_oferta.id;


--
-- Name: direcciones; Type: TABLE; Schema: public; Owner: -
--

CREATE TABLE public.direcciones (
    id integer NOT NULL,
    cliente_id integer,
    proveedor_id integer,
    partner_id integer,
    local_proveedor_id integer,
    tipo_direccion public.tipo_direccion_enum NOT NULL,
    provincia_id integer,
    canton_id integer,
    parroquia_id integer,
    zona character varying(100),
    barrio character varying(100),
    sector character varying(100),
    lotizacion character varying(100),
    edificio character varying(100),
    avenida_principal character varying(150),
    avenida_secundaria character varying(150),
    numero_casa character varying(20),
    referencia text NOT NULL,
    detalles text,
    latitud numeric(10,8) NOT NULL,
    longitud numeric(11,8) NOT NULL,
    coordenada_google_maps text,
    es_principal boolean DEFAULT false,
    estado public.estado_enum DEFAULT 'ACTIVO'::public.estado_enum,
    created_at timestamp without time zone DEFAULT now(),
    updated_at timestamp without time zone DEFAULT now()
);


--
-- Name: direcciones_id_seq; Type: SEQUENCE; Schema: public; Owner: -
--

CREATE SEQUENCE public.direcciones_id_seq
    AS integer
    START WITH 1
    INCREMENT BY 1
    NO MINVALUE
    NO MAXVALUE
    CACHE 1;


--
-- Name: direcciones_id_seq; Type: SEQUENCE OWNED BY; Schema: public; Owner: -
--

ALTER SEQUENCE public.direcciones_id_seq OWNED BY public.direcciones.id;


--
-- Name: dispositivos_usuario; Type: TABLE; Schema: public; Owner: -
--

CREATE TABLE public.dispositivos_usuario (
    id integer NOT NULL,
    usuario_id integer NOT NULL,
    fcm_token text NOT NULL,
    plataforma character varying(20) NOT NULL,
    created_at timestamp without time zone DEFAULT now() NOT NULL,
    updated_at timestamp without time zone DEFAULT now() NOT NULL,
    CONSTRAINT dispositivos_usuario_plataforma_check CHECK (((plataforma)::text = ANY (ARRAY[('android'::character varying)::text, ('ios'::character varying)::text, ('web'::character varying)::text])))
);


--
-- Name: dispositivos_usuario_id_seq; Type: SEQUENCE; Schema: public; Owner: -
--

CREATE SEQUENCE public.dispositivos_usuario_id_seq
    AS integer
    START WITH 1
    INCREMENT BY 1
    NO MINVALUE
    NO MAXVALUE
    CACHE 1;


--
-- Name: dispositivos_usuario_id_seq; Type: SEQUENCE OWNED BY; Schema: public; Owner: -
--

ALTER SEQUENCE public.dispositivos_usuario_id_seq OWNED BY public.dispositivos_usuario.id;


--
-- Name: documentos; Type: TABLE; Schema: public; Owner: -
--

CREATE TABLE public.documentos (
    id integer NOT NULL,
    proveedor_id integer,
    partner_id integer,
    tipo_documento public.tipo_documento_enum NOT NULL,
    nombre_archivo character varying(100) NOT NULL,
    ruta_archivo character varying(500),
    observaciones text,
    verificado boolean DEFAULT false,
    verificado_por integer,
    fecha_verificacion timestamp without time zone,
    estado public.estado_enum DEFAULT 'PENDIENTE'::public.estado_enum,
    created_at timestamp without time zone DEFAULT now(),
    updated_at timestamp without time zone DEFAULT now(),
    cliente_id integer,
    contenido_pdf bytea,
    mime_type character varying(100) DEFAULT 'application/pdf'::character varying NOT NULL,
    orden smallint DEFAULT 1 NOT NULL,
    solicitud_actualizacion_id integer
);


--
-- Name: documentos_id_seq; Type: SEQUENCE; Schema: public; Owner: -
--

CREATE SEQUENCE public.documentos_id_seq
    AS integer
    START WITH 1
    INCREMENT BY 1
    NO MINVALUE
    NO MAXVALUE
    CACHE 1;


--
-- Name: documentos_id_seq; Type: SEQUENCE OWNED BY; Schema: public; Owner: -
--

ALTER SEQUENCE public.documentos_id_seq OWNED BY public.documentos.id;


--
-- Name: email_pre_verification; Type: TABLE; Schema: public; Owner: -
--

CREATE TABLE public.email_pre_verification (
    id integer NOT NULL,
    email character varying(100) NOT NULL,
    verification_code character varying(6) NOT NULL,
    code_expires_at timestamp without time zone NOT NULL,
    user_data jsonb NOT NULL,
    created_at timestamp without time zone DEFAULT CURRENT_TIMESTAMP
);


--
-- Name: email_pre_verification_id_seq; Type: SEQUENCE; Schema: public; Owner: -
--

CREATE SEQUENCE public.email_pre_verification_id_seq
    AS integer
    START WITH 1
    INCREMENT BY 1
    NO MINVALUE
    NO MAXVALUE
    CACHE 1;


--
-- Name: email_pre_verification_id_seq; Type: SEQUENCE OWNED BY; Schema: public; Owner: -
--

ALTER SEQUENCE public.email_pre_verification_id_seq OWNED BY public.email_pre_verification.id;


--
-- Name: entregas; Type: TABLE; Schema: public; Owner: -
--

CREATE TABLE public.entregas (
    id integer NOT NULL,
    metodo_entrega public.tipo_entrega_enum DEFAULT 'EN_LOCAL'::public.tipo_entrega_enum,
    estado_entrega public.estado_entrega_enum DEFAULT 'PENDIENTE_PREPARACION'::public.estado_entrega_enum NOT NULL,
    nombre_receptor character varying(100),
    telefono_receptor character varying(20),
    costo_entrega numeric(10,4),
    direccion_entrega jsonb,
    codigo_seguimiento character varying(500),
    fecha_despacho timestamp without time zone,
    fecha_entrega timestamp without time zone,
    created_at timestamp without time zone DEFAULT now(),
    updated_at timestamp without time zone DEFAULT now(),
    transaccion_id integer,
    codigo_confirmacion character varying(20),
    fecha_lista timestamp without time zone,
    observaciones text,
    recordatorio_enviado boolean DEFAULT false,
    fecha_recordatorio_enviado timestamp without time zone,
    recordatorio_proveedor_enviado boolean DEFAULT false NOT NULL,
    fecha_recordatorio_proveedor_enviado timestamp without time zone,
    fecha_inicio_preparacion timestamp without time zone
);


--
-- Name: entregas_id_seq; Type: SEQUENCE; Schema: public; Owner: -
--

CREATE SEQUENCE public.entregas_id_seq
    AS integer
    START WITH 1
    INCREMENT BY 1
    NO MINVALUE
    NO MAXVALUE
    CACHE 1;


--
-- Name: entregas_id_seq; Type: SEQUENCE OWNED BY; Schema: public; Owner: -
--

ALTER SEQUENCE public.entregas_id_seq OWNED BY public.entregas.id;


--
-- Name: imagenes; Type: TABLE; Schema: public; Owner: -
--

CREATE TABLE public.imagenes (
    id uuid DEFAULT public.uuid_generate_v4() NOT NULL,
    contenido_base64 text NOT NULL
);


--
-- Name: imagenes_oferta; Type: TABLE; Schema: public; Owner: -
--

CREATE TABLE public.imagenes_oferta (
    id uuid DEFAULT public.uuid_generate_v4() NOT NULL,
    contenido_base64 text NOT NULL,
    created_at timestamp without time zone DEFAULT now()
);


--
-- Name: imagenes_solicitudes; Type: TABLE; Schema: public; Owner: -
--

CREATE TABLE public.imagenes_solicitudes (
    id uuid DEFAULT public.uuid_generate_v4() NOT NULL,
    contenido_base64 text NOT NULL,
    created_at timestamp without time zone DEFAULT now()
);


--
-- Name: imagenes_transferencias_bancarias; Type: TABLE; Schema: public; Owner: -
--

CREATE TABLE public.imagenes_transferencias_bancarias (
    id uuid DEFAULT public.uuid_generate_v4() NOT NULL,
    contenido_base64 text NOT NULL,
    created_at timestamp without time zone DEFAULT now(),
    transaccion_id integer
);


--
-- Name: ofertas; Type: TABLE; Schema: public; Owner: -
--

CREATE TABLE public.ofertas (
    id integer NOT NULL,
    solicitud_id integer NOT NULL,
    proveedor_id integer NOT NULL,
    local_id integer NOT NULL,
    descripcion text NOT NULL,
    total numeric(10,4) NOT NULL,
    foto_url character varying(500),
    fecha_aceptacion timestamp without time zone,
    estado public.estado_enum DEFAULT 'ACTIVO'::public.estado_enum,
    created_at timestamp without time zone DEFAULT now(),
    updated_at timestamp without time zone DEFAULT now(),
    imagen_id uuid,
    tiempo_retiro_tienda_minutos integer DEFAULT 0 NOT NULL,
    tiempo_envio_domicilio_minutos integer,
    costo_envio_domicilio numeric(10,4),
    ofrece_retiro_tienda boolean DEFAULT false NOT NULL,
    ofrece_envio_domicilio boolean DEFAULT false NOT NULL,
    tipo_entrega_seleccionado public.tipo_entrega_oferta_enum,
    recargo_entrega_seleccionado numeric(10,4),
    tiempo_entrega_seleccionado_minutos integer,
    total_final numeric(10,4),
    distancia_conduccion_km numeric(8,3),
    modo_calculo_distancia character varying(20),
    CONSTRAINT chk_ofertas_costo_envio_nn CHECK (((costo_envio_domicilio IS NULL) OR (costo_envio_domicilio >= (0)::numeric))),
    CONSTRAINT chk_ofertas_envio_config CHECK ((((NOT ofrece_envio_domicilio) AND (tiempo_envio_domicilio_minutos IS NULL) AND (costo_envio_domicilio IS NULL)) OR (ofrece_envio_domicilio AND (tiempo_envio_domicilio_minutos IS NOT NULL) AND (costo_envio_domicilio IS NOT NULL)))),
    CONSTRAINT chk_ofertas_modalidad_disponible CHECK ((ofrece_retiro_tienda OR ofrece_envio_domicilio)),
    CONSTRAINT chk_ofertas_recargo_sel_nn CHECK (((recargo_entrega_seleccionado IS NULL) OR (recargo_entrega_seleccionado >= (0)::numeric))),
    CONSTRAINT chk_ofertas_snapshot_completo CHECK ((((tipo_entrega_seleccionado IS NULL) AND (recargo_entrega_seleccionado IS NULL) AND (tiempo_entrega_seleccionado_minutos IS NULL) AND (total_final IS NULL)) OR ((tipo_entrega_seleccionado = 'RETIRO_TIENDA'::public.tipo_entrega_oferta_enum) AND (recargo_entrega_seleccionado IS NOT NULL) AND (tiempo_entrega_seleccionado_minutos IS NULL) AND (total_final IS NOT NULL)) OR ((tipo_entrega_seleccionado = 'ENVIO_DOMICILIO'::public.tipo_entrega_oferta_enum) AND (recargo_entrega_seleccionado IS NOT NULL) AND (tiempo_entrega_seleccionado_minutos IS NOT NULL) AND (total_final IS NOT NULL)))),
    CONSTRAINT chk_ofertas_tiempo_envio_nn CHECK (((tiempo_envio_domicilio_minutos IS NULL) OR (tiempo_envio_domicilio_minutos >= 0))),
    CONSTRAINT chk_ofertas_tiempo_retiro_nn CHECK ((tiempo_retiro_tienda_minutos >= 0)),
    CONSTRAINT chk_ofertas_tiempo_sel_nn CHECK (((tiempo_entrega_seleccionado_minutos IS NULL) OR (tiempo_entrega_seleccionado_minutos >= 0))),
    CONSTRAINT chk_ofertas_tipo_sel_disponible CHECK (((tipo_entrega_seleccionado IS NULL) OR ((tipo_entrega_seleccionado = 'RETIRO_TIENDA'::public.tipo_entrega_oferta_enum) AND ofrece_retiro_tienda) OR ((tipo_entrega_seleccionado = 'ENVIO_DOMICILIO'::public.tipo_entrega_oferta_enum) AND ofrece_envio_domicilio))),
    CONSTRAINT chk_ofertas_total_final_consistente CHECK (((total_final IS NULL) OR (recargo_entrega_seleccionado IS NULL) OR (total_final = (total + recargo_entrega_seleccionado)))),
    CONSTRAINT chk_ofertas_total_final_nn CHECK (((total_final IS NULL) OR (total_final >= (0)::numeric)))
);


--
-- Name: provincias; Type: TABLE; Schema: public; Owner: -
--

CREATE TABLE public.provincias (
    id integer NOT NULL,
    nombre character varying(50) NOT NULL,
    estado public.estado_enum DEFAULT 'ACTIVO'::public.estado_enum,
    created_at timestamp without time zone DEFAULT now(),
    updated_at timestamp without time zone DEFAULT now()
);


--
-- Name: solicitud_categoria; Type: TABLE; Schema: public; Owner: -
--

CREATE TABLE public.solicitud_categoria (
    solicitud_id integer NOT NULL,
    categoria_id integer NOT NULL,
    created_at timestamp without time zone DEFAULT now() NOT NULL
);


--
-- Name: solicitudes; Type: TABLE; Schema: public; Owner: -
--

CREATE TABLE public.solicitudes (
    id integer NOT NULL,
    cliente_id integer NOT NULL,
    descripcion text NOT NULL,
    tipo_solicitud public.tipo_solicitud_enum DEFAULT 'PRODUCTO'::public.tipo_solicitud_enum,
    latitud numeric(10,8) NOT NULL,
    longitud numeric(11,8) NOT NULL,
    radio_busqueda_km numeric(5,2) DEFAULT 5,
    fecha_expiracion timestamp without time zone,
    estado public.estado_enum DEFAULT 'ACTIVO'::public.estado_enum,
    created_at timestamp without time zone DEFAULT now(),
    updated_at timestamp without time zone DEFAULT now(),
    titulo character varying(150) DEFAULT ''::character varying NOT NULL,
    imagen_id uuid,
    fecha_cierre timestamp without time zone,
    categoria_id integer,
    categoria_otro character varying(100),
    cliente_direccion_id integer
);


--
-- Name: kpi_tiempo_ciclo_ciudad_categoria; Type: MATERIALIZED VIEW; Schema: public; Owner: -
--

CREATE MATERIALIZED VIEW public.kpi_tiempo_ciclo_ciudad_categoria AS
 WITH solicitud_categorias_fuente AS (
         SELECT s.id AS solicitud_id,
            s.categoria_id
           FROM public.solicitudes s
          WHERE (s.categoria_id IS NOT NULL)
        UNION
         SELECT sc.solicitud_id,
            sc.categoria_id
           FROM public.solicitud_categoria sc
        ), ciclos_detalle AS (
         SELECT s.id AS solicitud_id,
            o.id AS oferta_id,
            s.created_at AS fecha_solicitud,
            o.fecha_aceptacion,
            (EXTRACT(epoch FROM (o.fecha_aceptacion - s.created_at)) / 3600.0) AS tiempo_ciclo_horas,
            COALESCE(ca.nombre, 'SIN_CIUDAD'::character varying) AS ciudad,
            COALESCE(pr.nombre, 'SIN_PROVINCIA'::character varying) AS provincia,
            COALESCE(cat.nombre, s.categoria_otro, 'SIN_CATEGORIA'::character varying) AS categoria
           FROM ((((((public.solicitudes s
             JOIN public.ofertas o ON ((o.solicitud_id = s.id)))
             LEFT JOIN public.clientes_direcciones cd ON ((cd.id = s.cliente_direccion_id)))
             LEFT JOIN public.cantones ca ON ((ca.id = cd.canton_id)))
             LEFT JOIN public.provincias pr ON ((pr.id = cd.provincia_id)))
             LEFT JOIN solicitud_categorias_fuente scf ON ((scf.solicitud_id = s.id)))
             LEFT JOIN public.categorias cat ON ((cat.id = scf.categoria_id)))
          WHERE ((s.estado = 'ACEPTADA'::public.estado_enum) AND (o.estado = 'ACEPTADA'::public.estado_enum) AND (o.fecha_aceptacion IS NOT NULL) AND (o.fecha_aceptacion >= s.created_at))
        )
 SELECT provincia,
    ciudad,
    categoria,
    count(*) AS total_casos,
    round(avg(tiempo_ciclo_horas), 2) AS promedio_horas,
    round((percentile_cont((0.5)::double precision) WITHIN GROUP (ORDER BY ((tiempo_ciclo_horas)::double precision)))::numeric, 2) AS mediana_horas,
    round(min(tiempo_ciclo_horas), 2) AS minimo_horas,
    round(max(tiempo_ciclo_horas), 2) AS maximo_horas
   FROM ciclos_detalle d
  GROUP BY provincia, ciudad, categoria
  ORDER BY provincia, ciudad, categoria
  WITH NO DATA;


--
-- Name: kpi_tiempo_ciclo_semanal; Type: MATERIALIZED VIEW; Schema: public; Owner: -
--

CREATE MATERIALIZED VIEW public.kpi_tiempo_ciclo_semanal AS
 WITH ciclos AS (
         SELECT s.id AS solicitud_id,
            o.id AS oferta_id,
            s.created_at AS fecha_solicitud,
            o.fecha_aceptacion,
            (EXTRACT(epoch FROM (o.fecha_aceptacion - s.created_at)) / 3600.0) AS tiempo_ciclo_horas
           FROM (public.solicitudes s
             JOIN public.ofertas o ON ((o.solicitud_id = s.id)))
          WHERE ((s.estado = 'ACEPTADA'::public.estado_enum) AND (o.estado = 'ACEPTADA'::public.estado_enum) AND (o.fecha_aceptacion IS NOT NULL) AND (o.fecha_aceptacion >= s.created_at))
        )
 SELECT (date_trunc('week'::text, fecha_aceptacion))::date AS semana_inicio,
    count(*) AS total_casos,
    round(avg(tiempo_ciclo_horas), 2) AS promedio_horas,
    round((percentile_cont((0.5)::double precision) WITHIN GROUP (ORDER BY ((tiempo_ciclo_horas)::double precision)))::numeric, 2) AS mediana_horas,
    round(min(tiempo_ciclo_horas), 2) AS minimo_horas,
    round(max(tiempo_ciclo_horas), 2) AS maximo_horas
   FROM ciclos c
  GROUP BY (date_trunc('week'::text, fecha_aceptacion))
  ORDER BY ((date_trunc('week'::text, fecha_aceptacion))::date)
  WITH NO DATA;


--
-- Name: llamadas; Type: TABLE; Schema: public; Owner: -
--

CREATE TABLE public.llamadas (
    id integer NOT NULL,
    call_id uuid DEFAULT gen_random_uuid() NOT NULL,
    cliente_id integer NOT NULL,
    proveedor_id integer NOT NULL,
    estado public.estado_llamada DEFAULT 'calling'::public.estado_llamada NOT NULL,
    canal_agora character varying(255),
    dispositivo_respondio_id integer,
    iniciada_at timestamp without time zone DEFAULT now() NOT NULL,
    timbrado_at timestamp without time zone,
    aceptada_at timestamp without time zone,
    finalizada_at timestamp without time zone,
    razon_fin character varying(50),
    created_at timestamp without time zone DEFAULT now() NOT NULL,
    updated_at timestamp without time zone DEFAULT now() NOT NULL,
    conversacion_id integer,
    chat_mensaje_id integer
);


--
-- Name: llamadas_id_seq; Type: SEQUENCE; Schema: public; Owner: -
--

CREATE SEQUENCE public.llamadas_id_seq
    AS integer
    START WITH 1
    INCREMENT BY 1
    NO MINVALUE
    NO MAXVALUE
    CACHE 1;


--
-- Name: llamadas_id_seq; Type: SEQUENCE OWNED BY; Schema: public; Owner: -
--

ALTER SEQUENCE public.llamadas_id_seq OWNED BY public.llamadas.id;


--
-- Name: locales_proveedor; Type: TABLE; Schema: public; Owner: -
--

CREATE TABLE public.locales_proveedor (
    id integer NOT NULL,
    proveedor_id integer NOT NULL,
    matriz_id integer,
    tipo_local public.tipo_local_enum NOT NULL,
    codigo_local character varying(20) NOT NULL,
    nombre_local character varying(100),
    activo_recibir_solicitudes boolean DEFAULT true,
    estado public.estado_enum DEFAULT 'ACTIVO'::public.estado_enum,
    created_at timestamp without time zone DEFAULT now(),
    updated_at timestamp without time zone DEFAULT now()
);


--
-- Name: locales_proveedor_id_seq; Type: SEQUENCE; Schema: public; Owner: -
--

CREATE SEQUENCE public.locales_proveedor_id_seq
    AS integer
    START WITH 1
    INCREMENT BY 1
    NO MINVALUE
    NO MAXVALUE
    CACHE 1;


--
-- Name: locales_proveedor_id_seq; Type: SEQUENCE OWNED BY; Schema: public; Owner: -
--

ALTER SEQUENCE public.locales_proveedor_id_seq OWNED BY public.locales_proveedor.id;


--
-- Name: log_actividad; Type: TABLE; Schema: public; Owner: -
--

CREATE TABLE public.log_actividad (
    id integer NOT NULL,
    usuario_id integer,
    accion character varying(100) NOT NULL,
    tabla_afectada character varying(50),
    registro_id integer,
    ip_address character varying(45),
    user_agent text,
    created_at timestamp without time zone DEFAULT now()
);


--
-- Name: log_actividad_id_seq; Type: SEQUENCE; Schema: public; Owner: -
--

CREATE SEQUENCE public.log_actividad_id_seq
    AS integer
    START WITH 1
    INCREMENT BY 1
    NO MINVALUE
    NO MAXVALUE
    CACHE 1;


--
-- Name: log_actividad_id_seq; Type: SEQUENCE OWNED BY; Schema: public; Owner: -
--

ALTER SEQUENCE public.log_actividad_id_seq OWNED BY public.log_actividad.id;


--
-- Name: mensajes; Type: TABLE; Schema: public; Owner: -
--

CREATE TABLE public.mensajes (
    id bigint NOT NULL,
    conversacion_id bigint NOT NULL,
    remitente_tipo character varying(10) NOT NULL,
    remitente_id integer NOT NULL,
    contenido text,
    tipo_contenido character varying(10) DEFAULT 'TEXT'::character varying NOT NULL,
    imagen_base64 text,
    enviado_at timestamp with time zone DEFAULT now() NOT NULL,
    leido_at timestamp with time zone,
    CONSTRAINT chk_mensaje_tiene_contenido CHECK (((contenido IS NOT NULL) OR (imagen_base64 IS NOT NULL))),
    CONSTRAINT chk_mensaje_tipo_contenido CHECK (((tipo_contenido)::text = ANY (ARRAY[('TEXT'::character varying)::text, ('IMAGE'::character varying)::text, ('CALL'::character varying)::text, ('EVENT'::character varying)::text]))),
    CONSTRAINT mensajes_remitente_tipo_check CHECK (((remitente_tipo)::text = ANY (ARRAY[('CLIENTE'::character varying)::text, ('PROVEEDOR'::character varying)::text])))
);


--
-- Name: mensajes_id_seq; Type: SEQUENCE; Schema: public; Owner: -
--

CREATE SEQUENCE public.mensajes_id_seq
    START WITH 1
    INCREMENT BY 1
    NO MINVALUE
    NO MAXVALUE
    CACHE 1;


--
-- Name: mensajes_id_seq; Type: SEQUENCE OWNED BY; Schema: public; Owner: -
--

ALTER SEQUENCE public.mensajes_id_seq OWNED BY public.mensajes.id;


--
-- Name: notificaciones; Type: TABLE; Schema: public; Owner: -
--

CREATE TABLE public.notificaciones (
    id integer NOT NULL,
    usuario_id integer NOT NULL,
    title character varying(255) NOT NULL,
    body text NOT NULL,
    type character varying(50) DEFAULT 'GENERAL'::character varying NOT NULL,
    data jsonb,
    target_route character varying(500),
    is_read boolean DEFAULT false NOT NULL,
    created_at timestamp with time zone DEFAULT now() NOT NULL,
    es_finalizada boolean DEFAULT false NOT NULL
);


--
-- Name: notificaciones_id_seq; Type: SEQUENCE; Schema: public; Owner: -
--

CREATE SEQUENCE public.notificaciones_id_seq
    AS integer
    START WITH 1
    INCREMENT BY 1
    NO MINVALUE
    NO MAXVALUE
    CACHE 1;


--
-- Name: notificaciones_id_seq; Type: SEQUENCE OWNED BY; Schema: public; Owner: -
--

ALTER SEQUENCE public.notificaciones_id_seq OWNED BY public.notificaciones.id;


--
-- Name: ofertas_id_seq; Type: SEQUENCE; Schema: public; Owner: -
--

CREATE SEQUENCE public.ofertas_id_seq
    AS integer
    START WITH 1
    INCREMENT BY 1
    NO MINVALUE
    NO MAXVALUE
    CACHE 1;


--
-- Name: ofertas_id_seq; Type: SEQUENCE OWNED BY; Schema: public; Owner: -
--

ALTER SEQUENCE public.ofertas_id_seq OWNED BY public.ofertas.id;


--
-- Name: ordenes; Type: TABLE; Schema: public; Owner: -
--

CREATE TABLE public.ordenes (
    id integer NOT NULL,
    oferta_id integer NOT NULL,
    solicitud_id integer NOT NULL,
    cliente_id integer NOT NULL,
    proveedor_id integer NOT NULL,
    estado_orden public.estado_orden DEFAULT 'PENDIENTE_PAGO'::public.estado_orden,
    transaccion_id integer,
    entrega_id integer NOT NULL,
    total numeric(10,4),
    created_at timestamp without time zone DEFAULT now(),
    updated_at timestamp without time zone DEFAULT now()
);


--
-- Name: ordenes_id_seq; Type: SEQUENCE; Schema: public; Owner: -
--

CREATE SEQUENCE public.ordenes_id_seq
    AS integer
    START WITH 1
    INCREMENT BY 1
    NO MINVALUE
    NO MAXVALUE
    CACHE 1;


--
-- Name: ordenes_id_seq; Type: SEQUENCE OWNED BY; Schema: public; Owner: -
--

ALTER SEQUENCE public.ordenes_id_seq OWNED BY public.ordenes.id;


--
-- Name: parroquias; Type: TABLE; Schema: public; Owner: -
--

CREATE TABLE public.parroquias (
    id integer NOT NULL,
    canton_id integer NOT NULL,
    nombre character varying(50) NOT NULL,
    estado public.estado_enum DEFAULT 'ACTIVO'::public.estado_enum,
    created_at timestamp without time zone DEFAULT now(),
    updated_at timestamp without time zone DEFAULT now()
);


--
-- Name: parroquias_id_seq; Type: SEQUENCE; Schema: public; Owner: -
--

CREATE SEQUENCE public.parroquias_id_seq
    AS integer
    START WITH 1
    INCREMENT BY 1
    NO MINVALUE
    NO MAXVALUE
    CACHE 1;


--
-- Name: parroquias_id_seq; Type: SEQUENCE OWNED BY; Schema: public; Owner: -
--

ALTER SEQUENCE public.parroquias_id_seq OWNED BY public.parroquias.id;


--
-- Name: partners; Type: TABLE; Schema: public; Owner: -
--

CREATE TABLE public.partners (
    id integer NOT NULL,
    tipo_persona public.tipo_persona_enum NOT NULL,
    ruc character varying(13) NOT NULL,
    cedula character varying(10),
    codigo_partner character varying(20) NOT NULL,
    nombre_comercial character varying(255),
    razon_social character varying(255),
    primer_nombre_representante character varying(30),
    segundo_nombre_representante character varying(30),
    apellido_paterno_representante character varying(30),
    apellido_materno_representante character varying(30),
    fecha_nacimiento_representante date,
    sexo_representante public.sexo_enum,
    edad integer,
    fecha_creacion_empresa date,
    vendedor_asignado character varying(100),
    contrato_firmado boolean DEFAULT false,
    fecha_firma_contrato timestamp without time zone,
    fecha_verificacion timestamp without time zone,
    verificado_por integer,
    estado public.estado_enum DEFAULT 'PENDIENTE'::public.estado_enum,
    created_at timestamp without time zone DEFAULT now(),
    updated_at timestamp without time zone DEFAULT now()
);


--
-- Name: partners_id_seq; Type: SEQUENCE; Schema: public; Owner: -
--

CREATE SEQUENCE public.partners_id_seq
    AS integer
    START WITH 1
    INCREMENT BY 1
    NO MINVALUE
    NO MAXVALUE
    CACHE 1;


--
-- Name: partners_id_seq; Type: SEQUENCE OWNED BY; Schema: public; Owner: -
--

ALTER SEQUENCE public.partners_id_seq OWNED BY public.partners.id;


--
-- Name: password_resets; Type: TABLE; Schema: public; Owner: -
--

CREATE TABLE public.password_resets (
    id integer NOT NULL,
    usuario_id integer NOT NULL,
    token character varying(500) NOT NULL,
    email character varying(100) NOT NULL,
    expires_at timestamp without time zone NOT NULL,
    used_at timestamp without time zone,
    estado public.estadoenum NOT NULL,
    created_at timestamp without time zone NOT NULL,
    updated_at timestamp without time zone NOT NULL,
    code character varying(10)
);


--
-- Name: password_resets_id_seq; Type: SEQUENCE; Schema: public; Owner: -
--

CREATE SEQUENCE public.password_resets_id_seq
    AS integer
    START WITH 1
    INCREMENT BY 1
    NO MINVALUE
    NO MAXVALUE
    CACHE 1;


--
-- Name: password_resets_id_seq; Type: SEQUENCE OWNED BY; Schema: public; Owner: -
--

ALTER SEQUENCE public.password_resets_id_seq OWNED BY public.password_resets.id;


--
-- Name: proveedor_categoria; Type: TABLE; Schema: public; Owner: -
--

CREATE TABLE public.proveedor_categoria (
    proveedor_id integer NOT NULL,
    categoria_id integer NOT NULL,
    created_at timestamp without time zone DEFAULT now() NOT NULL
);


--
-- Name: proveedores; Type: TABLE; Schema: public; Owner: -
--

CREATE TABLE public.proveedores (
    id integer NOT NULL,
    usuario_id integer NOT NULL,
    tipo_persona public.tipo_persona_enum NOT NULL,
    ruc character varying(13) NOT NULL,
    cedula character varying(10),
    codigo_proveedor character varying(20) NOT NULL,
    nombre_comercial character varying(255),
    razon_social character varying(255),
    primer_nombre_representante character varying(30),
    segundo_nombre_representante character varying(30),
    apellido_paterno_representante character varying(30),
    apellido_materno_representante character varying(30),
    fecha_nacimiento_representante date,
    sexo_representante public.sexo_enum,
    fecha_creacion_empresa date,
    vendedor_asignado character varying(100),
    fecha_verificacion timestamp without time zone,
    verificado_por integer,
    estado public.estado_enum DEFAULT 'PENDIENTE'::public.estado_enum,
    created_at timestamp without time zone DEFAULT now(),
    updated_at timestamp without time zone DEFAULT now(),
    foto_perfil_id uuid
);


--
-- Name: proveedores_id_seq; Type: SEQUENCE; Schema: public; Owner: -
--

CREATE SEQUENCE public.proveedores_id_seq
    AS integer
    START WITH 1
    INCREMENT BY 1
    NO MINVALUE
    NO MAXVALUE
    CACHE 1;


--
-- Name: proveedores_id_seq; Type: SEQUENCE OWNED BY; Schema: public; Owner: -
--

ALTER SEQUENCE public.proveedores_id_seq OWNED BY public.proveedores.id;


--
-- Name: provincias_id_seq; Type: SEQUENCE; Schema: public; Owner: -
--

CREATE SEQUENCE public.provincias_id_seq
    AS integer
    START WITH 1
    INCREMENT BY 1
    NO MINVALUE
    NO MAXVALUE
    CACHE 1;


--
-- Name: provincias_id_seq; Type: SEQUENCE OWNED BY; Schema: public; Owner: -
--

ALTER SEQUENCE public.provincias_id_seq OWNED BY public.provincias.id;


--
-- Name: recordatorios_entrega; Type: TABLE; Schema: public; Owner: -
--

CREATE TABLE public.recordatorios_entrega (
    id integer NOT NULL,
    entrega_id integer NOT NULL,
    transaccion_id integer,
    usuario_id integer NOT NULL,
    destinatario character varying(20) NOT NULL,
    tipo_recordatorio character varying(80) NOT NULL,
    metodo_entrega character varying(30),
    estado_entrega character varying(40),
    ventana_inicio timestamp without time zone NOT NULL,
    ventana_fin timestamp without time zone,
    title character varying(255) NOT NULL,
    body text NOT NULL,
    payload jsonb,
    canal character varying(20) DEFAULT 'FCM'::character varying NOT NULL,
    enviado_at timestamp with time zone DEFAULT now() NOT NULL,
    created_at timestamp with time zone DEFAULT now() NOT NULL,
    CONSTRAINT recordatorios_entrega_destinatario_check CHECK (((destinatario)::text = ANY (ARRAY[('CLIENTE'::character varying)::text, ('PROVEEDOR'::character varying)::text])))
);


--
-- Name: recordatorios_entrega_id_seq; Type: SEQUENCE; Schema: public; Owner: -
--

CREATE SEQUENCE public.recordatorios_entrega_id_seq
    AS integer
    START WITH 1
    INCREMENT BY 1
    NO MINVALUE
    NO MAXVALUE
    CACHE 1;


--
-- Name: recordatorios_entrega_id_seq; Type: SEQUENCE OWNED BY; Schema: public; Owner: -
--

ALTER SEQUENCE public.recordatorios_entrega_id_seq OWNED BY public.recordatorios_entrega.id;


--
-- Name: refresh_tokens; Type: TABLE; Schema: public; Owner: -
--

CREATE TABLE public.refresh_tokens (
    id integer NOT NULL,
    usuario_id integer NOT NULL,
    token_hash character varying(64) NOT NULL,
    expires_at timestamp with time zone NOT NULL,
    revoked_at timestamp with time zone,
    created_at timestamp with time zone DEFAULT now()
);


--
-- Name: refresh_tokens_id_seq; Type: SEQUENCE; Schema: public; Owner: -
--

CREATE SEQUENCE public.refresh_tokens_id_seq
    AS integer
    START WITH 1
    INCREMENT BY 1
    NO MINVALUE
    NO MAXVALUE
    CACHE 1;


--
-- Name: refresh_tokens_id_seq; Type: SEQUENCE OWNED BY; Schema: public; Owner: -
--

ALTER SEQUENCE public.refresh_tokens_id_seq OWNED BY public.refresh_tokens.id;


--
-- Name: sectores; Type: TABLE; Schema: public; Owner: -
--

CREATE TABLE public.sectores (
    id integer NOT NULL,
    nombre character varying(50) NOT NULL,
    estado character varying(20) DEFAULT 'ACTIVO'::character varying NOT NULL,
    created_at timestamp without time zone DEFAULT now() NOT NULL,
    updated_at timestamp without time zone DEFAULT now() NOT NULL
);


--
-- Name: sectores_id_seq; Type: SEQUENCE; Schema: public; Owner: -
--

CREATE SEQUENCE public.sectores_id_seq
    AS integer
    START WITH 1
    INCREMENT BY 1
    NO MINVALUE
    NO MAXVALUE
    CACHE 1;


--
-- Name: sectores_id_seq; Type: SEQUENCE OWNED BY; Schema: public; Owner: -
--

ALTER SEQUENCE public.sectores_id_seq OWNED BY public.sectores.id;


--
-- Name: solicitudes_actualizacion_identidad; Type: TABLE; Schema: public; Owner: -
--

CREATE TABLE public.solicitudes_actualizacion_identidad (
    id integer NOT NULL,
    cliente_id integer,
    proveedor_id integer,
    pre_tipo_identificacion character varying(20),
    pre_numero_identificacion character varying(20),
    pre_ruc character varying(13),
    estado public.estado_solicitud_enum DEFAULT 'PENDIENTE'::public.estado_solicitud_enum NOT NULL,
    motivo_rechazo text,
    revisado_por integer,
    fecha_revision timestamp without time zone,
    created_at timestamp without time zone DEFAULT now() NOT NULL,
    updated_at timestamp without time zone DEFAULT now() NOT NULL,
    es_registro_inicial boolean DEFAULT false NOT NULL,
    CONSTRAINT chk_un_solo_perfil CHECK (((((cliente_id IS NOT NULL))::integer + ((proveedor_id IS NOT NULL))::integer) = 1))
);


--
-- Name: solicitudes_actualizacion_identidad_id_seq; Type: SEQUENCE; Schema: public; Owner: -
--

CREATE SEQUENCE public.solicitudes_actualizacion_identidad_id_seq
    AS integer
    START WITH 1
    INCREMENT BY 1
    NO MINVALUE
    NO MAXVALUE
    CACHE 1;


--
-- Name: solicitudes_actualizacion_identidad_id_seq; Type: SEQUENCE OWNED BY; Schema: public; Owner: -
--

ALTER SEQUENCE public.solicitudes_actualizacion_identidad_id_seq OWNED BY public.solicitudes_actualizacion_identidad.id;


--
-- Name: solicitudes_id_seq; Type: SEQUENCE; Schema: public; Owner: -
--

CREATE SEQUENCE public.solicitudes_id_seq
    AS integer
    START WITH 1
    INCREMENT BY 1
    NO MINVALUE
    NO MAXVALUE
    CACHE 1;


--
-- Name: solicitudes_id_seq; Type: SEQUENCE OWNED BY; Schema: public; Owner: -
--

ALTER SEQUENCE public.solicitudes_id_seq OWNED BY public.solicitudes.id;


--
-- Name: suscripciones; Type: TABLE; Schema: public; Owner: -
--

CREATE TABLE public.suscripciones (
    id integer NOT NULL,
    proveedor_id integer NOT NULL,
    tipo_plan public.tipo_plan_enum NOT NULL,
    fecha_inicio timestamp without time zone NOT NULL,
    fecha_fin timestamp without time zone NOT NULL,
    costo_suscripcion numeric(10,4) DEFAULT 0,
    auto_renovacion boolean DEFAULT false,
    estado public.estado_suscripcion_enum DEFAULT 'ACTIVA'::public.estado_suscripcion_enum,
    created_at timestamp without time zone DEFAULT now(),
    updated_at timestamp without time zone DEFAULT now()
);


--
-- Name: suscripciones_id_seq; Type: SEQUENCE; Schema: public; Owner: -
--

CREATE SEQUENCE public.suscripciones_id_seq
    AS integer
    START WITH 1
    INCREMENT BY 1
    NO MINVALUE
    NO MAXVALUE
    CACHE 1;


--
-- Name: suscripciones_id_seq; Type: SEQUENCE OWNED BY; Schema: public; Owner: -
--

ALTER SEQUENCE public.suscripciones_id_seq OWNED BY public.suscripciones.id;


--
-- Name: telefonos; Type: TABLE; Schema: public; Owner: -
--

CREATE TABLE public.telefonos (
    id integer NOT NULL,
    cliente_id integer,
    proveedor_id integer,
    partner_id integer,
    local_proveedor_id integer,
    tipo_telefono public.tipo_telefono_enum NOT NULL,
    numero character varying(20) NOT NULL,
    extension character varying(10),
    verificado boolean DEFAULT false,
    fecha_verificacion timestamp without time zone,
    estado public.estado_enum DEFAULT 'ACTIVO'::public.estado_enum,
    created_at timestamp without time zone DEFAULT now(),
    updated_at timestamp without time zone DEFAULT now()
);


--
-- Name: telefonos_id_seq; Type: SEQUENCE; Schema: public; Owner: -
--

CREATE SEQUENCE public.telefonos_id_seq
    AS integer
    START WITH 1
    INCREMENT BY 1
    NO MINVALUE
    NO MAXVALUE
    CACHE 1;


--
-- Name: telefonos_id_seq; Type: SEQUENCE OWNED BY; Schema: public; Owner: -
--

ALTER SEQUENCE public.telefonos_id_seq OWNED BY public.telefonos.id;


--
-- Name: transacciones; Type: TABLE; Schema: public; Owner: -
--

CREATE TABLE public.transacciones (
    id integer NOT NULL,
    orden_id integer,
    cliente_id integer NOT NULL,
    proveedor_id integer NOT NULL,
    monto_total numeric(10,4) NOT NULL,
    comision_plataforma numeric(10,4),
    url_foto_transferencia character varying(500),
    metodo_pago public.metodo_pago_enum NOT NULL,
    fecha_pago timestamp without time zone,
    fecha_entrega timestamp without time zone,
    codigo_verificacion character varying(500),
    estado public.estado_transaccion_enum DEFAULT 'PENDIENTE'::public.estado_transaccion_enum,
    created_at timestamp without time zone DEFAULT now(),
    updated_at timestamp without time zone DEFAULT now()
);


--
-- Name: transacciones_id_seq; Type: SEQUENCE; Schema: public; Owner: -
--

CREATE SEQUENCE public.transacciones_id_seq
    AS integer
    START WITH 1
    INCREMENT BY 1
    NO MINVALUE
    NO MAXVALUE
    CACHE 1;


--
-- Name: transacciones_id_seq; Type: SEQUENCE OWNED BY; Schema: public; Owner: -
--

ALTER SEQUENCE public.transacciones_id_seq OWNED BY public.transacciones.id;


--
-- Name: transferencias; Type: TABLE; Schema: public; Owner: -
--

CREATE TABLE public.transferencias (
    id integer NOT NULL,
    cuenta_origen_id integer NOT NULL,
    cuenta_destino_id integer NOT NULL,
    transaccion_id integer,
    referencia character varying(255),
    fecha_transferencia timestamp without time zone DEFAULT now()
);


--
-- Name: transferencias_id_seq; Type: SEQUENCE; Schema: public; Owner: -
--

CREATE SEQUENCE public.transferencias_id_seq
    AS integer
    START WITH 1
    INCREMENT BY 1
    NO MINVALUE
    NO MAXVALUE
    CACHE 1;


--
-- Name: transferencias_id_seq; Type: SEQUENCE OWNED BY; Schema: public; Owner: -
--

ALTER SEQUENCE public.transferencias_id_seq OWNED BY public.transferencias.id;


--
-- Name: usuarios; Type: TABLE; Schema: public; Owner: -
--

CREATE TABLE public.usuarios (
    id integer NOT NULL,
    email character varying(100) NOT NULL,
    password_hash character varying(255) NOT NULL,
    numero_dactilar character varying(50),
    cuenta_concurrente boolean DEFAULT false,
    acepta_terminos boolean DEFAULT false,
    acepta_uso_datos boolean DEFAULT false,
    fecha_aceptacion_terminos timestamp without time zone,
    fecha_aceptacion_datos timestamp without time zone,
    ultimo_acceso timestamp without time zone,
    bloqueado_hasta timestamp without time zone,
    estado public.estado_enum DEFAULT 'PENDIENTE'::public.estado_enum,
    created_at timestamp without time zone DEFAULT now(),
    updated_at timestamp without time zone DEFAULT now(),
    fcm_token text,
    current_platform text,
    email_verification_code character varying(6),
    code_expires_at timestamp without time zone,
    email_verified boolean DEFAULT false,
    recordatorios_cliente_activos boolean DEFAULT true NOT NULL,
    recordatorios_proveedor_activos boolean DEFAULT true NOT NULL
);


--
-- Name: usuarios_id_seq; Type: SEQUENCE; Schema: public; Owner: -
--

CREATE SEQUENCE public.usuarios_id_seq
    AS integer
    START WITH 1
    INCREMENT BY 1
    NO MINVALUE
    NO MAXVALUE
    CACHE 1;


--
-- Name: usuarios_id_seq; Type: SEQUENCE OWNED BY; Schema: public; Owner: -
--

ALTER SEQUENCE public.usuarios_id_seq OWNED BY public.usuarios.id;


--
-- Name: usuarios_roles; Type: TABLE; Schema: public; Owner: -
--

CREATE TABLE public.usuarios_roles (
    id integer NOT NULL,
    usuario_id integer NOT NULL,
    rol public.rol_usuario_enum NOT NULL,
    activo boolean DEFAULT true,
    created_at timestamp without time zone DEFAULT now(),
    updated_at timestamp without time zone DEFAULT now()
);


--
-- Name: usuarios_roles_id_seq; Type: SEQUENCE; Schema: public; Owner: -
--

CREATE SEQUENCE public.usuarios_roles_id_seq
    AS integer
    START WITH 1
    INCREMENT BY 1
    NO MINVALUE
    NO MAXVALUE
    CACHE 1;


--
-- Name: usuarios_roles_id_seq; Type: SEQUENCE OWNED BY; Schema: public; Owner: -
--

ALTER SEQUENCE public.usuarios_roles_id_seq OWNED BY public.usuarios_roles.id;


--
-- Name: bancos id; Type: DEFAULT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.bancos ALTER COLUMN id SET DEFAULT nextval('public.bancos_id_seq'::regclass);


--
-- Name: calificaciones id; Type: DEFAULT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.calificaciones ALTER COLUMN id SET DEFAULT nextval('public.calificaciones_id_seq'::regclass);


--
-- Name: calificaciones_app id; Type: DEFAULT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.calificaciones_app ALTER COLUMN id SET DEFAULT nextval('public.calificaciones_app_id_seq'::regclass);


--
-- Name: cantones id; Type: DEFAULT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.cantones ALTER COLUMN id SET DEFAULT nextval('public.cantones_id_seq'::regclass);


--
-- Name: categorias id; Type: DEFAULT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.categorias ALTER COLUMN id SET DEFAULT nextval('public.categorias_id_seq'::regclass);


--
-- Name: clientes id; Type: DEFAULT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.clientes ALTER COLUMN id SET DEFAULT nextval('public.clientes_id_seq'::regclass);


--
-- Name: conversaciones id; Type: DEFAULT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.conversaciones ALTER COLUMN id SET DEFAULT nextval('public.conversaciones_id_seq'::regclass);


--
-- Name: cuentas id; Type: DEFAULT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.cuentas ALTER COLUMN id SET DEFAULT nextval('public.cuentas_id_seq'::regclass);


--
-- Name: detalles_oferta id; Type: DEFAULT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.detalles_oferta ALTER COLUMN id SET DEFAULT nextval('public.detalles_oferta_id_seq'::regclass);


--
-- Name: direcciones id; Type: DEFAULT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.direcciones ALTER COLUMN id SET DEFAULT nextval('public.direcciones_id_seq'::regclass);


--
-- Name: dispositivos_usuario id; Type: DEFAULT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.dispositivos_usuario ALTER COLUMN id SET DEFAULT nextval('public.dispositivos_usuario_id_seq'::regclass);


--
-- Name: documentos id; Type: DEFAULT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.documentos ALTER COLUMN id SET DEFAULT nextval('public.documentos_id_seq'::regclass);


--
-- Name: email_pre_verification id; Type: DEFAULT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.email_pre_verification ALTER COLUMN id SET DEFAULT nextval('public.email_pre_verification_id_seq'::regclass);


--
-- Name: entregas id; Type: DEFAULT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.entregas ALTER COLUMN id SET DEFAULT nextval('public.entregas_id_seq'::regclass);


--
-- Name: llamadas id; Type: DEFAULT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.llamadas ALTER COLUMN id SET DEFAULT nextval('public.llamadas_id_seq'::regclass);


--
-- Name: locales_proveedor id; Type: DEFAULT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.locales_proveedor ALTER COLUMN id SET DEFAULT nextval('public.locales_proveedor_id_seq'::regclass);


--
-- Name: log_actividad id; Type: DEFAULT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.log_actividad ALTER COLUMN id SET DEFAULT nextval('public.log_actividad_id_seq'::regclass);


--
-- Name: mensajes id; Type: DEFAULT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.mensajes ALTER COLUMN id SET DEFAULT nextval('public.mensajes_id_seq'::regclass);


--
-- Name: notificaciones id; Type: DEFAULT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.notificaciones ALTER COLUMN id SET DEFAULT nextval('public.notificaciones_id_seq'::regclass);


--
-- Name: ofertas id; Type: DEFAULT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.ofertas ALTER COLUMN id SET DEFAULT nextval('public.ofertas_id_seq'::regclass);


--
-- Name: ordenes id; Type: DEFAULT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.ordenes ALTER COLUMN id SET DEFAULT nextval('public.ordenes_id_seq'::regclass);


--
-- Name: parroquias id; Type: DEFAULT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.parroquias ALTER COLUMN id SET DEFAULT nextval('public.parroquias_id_seq'::regclass);


--
-- Name: partners id; Type: DEFAULT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.partners ALTER COLUMN id SET DEFAULT nextval('public.partners_id_seq'::regclass);


--
-- Name: password_resets id; Type: DEFAULT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.password_resets ALTER COLUMN id SET DEFAULT nextval('public.password_resets_id_seq'::regclass);


--
-- Name: proveedores id; Type: DEFAULT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.proveedores ALTER COLUMN id SET DEFAULT nextval('public.proveedores_id_seq'::regclass);


--
-- Name: provincias id; Type: DEFAULT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.provincias ALTER COLUMN id SET DEFAULT nextval('public.provincias_id_seq'::regclass);


--
-- Name: recordatorios_entrega id; Type: DEFAULT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.recordatorios_entrega ALTER COLUMN id SET DEFAULT nextval('public.recordatorios_entrega_id_seq'::regclass);


--
-- Name: refresh_tokens id; Type: DEFAULT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.refresh_tokens ALTER COLUMN id SET DEFAULT nextval('public.refresh_tokens_id_seq'::regclass);


--
-- Name: sectores id; Type: DEFAULT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.sectores ALTER COLUMN id SET DEFAULT nextval('public.sectores_id_seq'::regclass);


--
-- Name: solicitudes id; Type: DEFAULT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.solicitudes ALTER COLUMN id SET DEFAULT nextval('public.solicitudes_id_seq'::regclass);


--
-- Name: solicitudes_actualizacion_identidad id; Type: DEFAULT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.solicitudes_actualizacion_identidad ALTER COLUMN id SET DEFAULT nextval('public.solicitudes_actualizacion_identidad_id_seq'::regclass);


--
-- Name: suscripciones id; Type: DEFAULT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.suscripciones ALTER COLUMN id SET DEFAULT nextval('public.suscripciones_id_seq'::regclass);


--
-- Name: telefonos id; Type: DEFAULT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.telefonos ALTER COLUMN id SET DEFAULT nextval('public.telefonos_id_seq'::regclass);


--
-- Name: transacciones id; Type: DEFAULT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.transacciones ALTER COLUMN id SET DEFAULT nextval('public.transacciones_id_seq'::regclass);


--
-- Name: transferencias id; Type: DEFAULT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.transferencias ALTER COLUMN id SET DEFAULT nextval('public.transferencias_id_seq'::regclass);


--
-- Name: usuarios id; Type: DEFAULT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.usuarios ALTER COLUMN id SET DEFAULT nextval('public.usuarios_id_seq'::regclass);


--
-- Name: usuarios_roles id; Type: DEFAULT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.usuarios_roles ALTER COLUMN id SET DEFAULT nextval('public.usuarios_roles_id_seq'::regclass);


--
-- Name: bancos bancos_pkey; Type: CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.bancos
    ADD CONSTRAINT bancos_pkey PRIMARY KEY (id);


--
-- Name: calificaciones_app calificaciones_app_pkey; Type: CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.calificaciones_app
    ADD CONSTRAINT calificaciones_app_pkey PRIMARY KEY (id);


--
-- Name: calificaciones calificaciones_pkey; Type: CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.calificaciones
    ADD CONSTRAINT calificaciones_pkey PRIMARY KEY (id);


--
-- Name: cantones cantones_pkey; Type: CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.cantones
    ADD CONSTRAINT cantones_pkey PRIMARY KEY (id);


--
-- Name: categorias categorias_pkey; Type: CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.categorias
    ADD CONSTRAINT categorias_pkey PRIMARY KEY (id);


--
-- Name: clientes clientes_codigo_cliente_key; Type: CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.clientes
    ADD CONSTRAINT clientes_codigo_cliente_key UNIQUE (codigo_cliente);


--
-- Name: clientes_direcciones clientes_direcciones_pkey; Type: CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.clientes_direcciones
    ADD CONSTRAINT clientes_direcciones_pkey PRIMARY KEY (id);


--
-- Name: clientes clientes_pkey; Type: CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.clientes
    ADD CONSTRAINT clientes_pkey PRIMARY KEY (id);


--
-- Name: clientes clientes_usuario_id_key; Type: CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.clientes
    ADD CONSTRAINT clientes_usuario_id_key UNIQUE (usuario_id);


--
-- Name: conversaciones conversaciones_pkey; Type: CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.conversaciones
    ADD CONSTRAINT conversaciones_pkey PRIMARY KEY (id);


--
-- Name: cuentas cuentas_numero_cuenta_key; Type: CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.cuentas
    ADD CONSTRAINT cuentas_numero_cuenta_key UNIQUE (numero_cuenta);


--
-- Name: cuentas cuentas_pkey; Type: CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.cuentas
    ADD CONSTRAINT cuentas_pkey PRIMARY KEY (id);


--
-- Name: detalles_oferta detalles_oferta_pkey; Type: CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.detalles_oferta
    ADD CONSTRAINT detalles_oferta_pkey PRIMARY KEY (id);


--
-- Name: direcciones direcciones_pkey; Type: CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.direcciones
    ADD CONSTRAINT direcciones_pkey PRIMARY KEY (id);


--
-- Name: dispositivos_usuario dispositivos_usuario_pkey; Type: CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.dispositivos_usuario
    ADD CONSTRAINT dispositivos_usuario_pkey PRIMARY KEY (id);


--
-- Name: documentos documentos_pkey; Type: CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.documentos
    ADD CONSTRAINT documentos_pkey PRIMARY KEY (id);


--
-- Name: email_pre_verification email_pre_verification_email_key; Type: CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.email_pre_verification
    ADD CONSTRAINT email_pre_verification_email_key UNIQUE (email);


--
-- Name: email_pre_verification email_pre_verification_pkey; Type: CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.email_pre_verification
    ADD CONSTRAINT email_pre_verification_pkey PRIMARY KEY (id);


--
-- Name: entregas entregas_pkey; Type: CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.entregas
    ADD CONSTRAINT entregas_pkey PRIMARY KEY (id);


--
-- Name: imagenes_oferta imagenes_oferta_pkey; Type: CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.imagenes_oferta
    ADD CONSTRAINT imagenes_oferta_pkey PRIMARY KEY (id);


--
-- Name: imagenes imagenes_pkey; Type: CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.imagenes
    ADD CONSTRAINT imagenes_pkey PRIMARY KEY (id);


--
-- Name: imagenes_solicitudes imagenes_solicitudes_pkey; Type: CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.imagenes_solicitudes
    ADD CONSTRAINT imagenes_solicitudes_pkey PRIMARY KEY (id);


--
-- Name: imagenes_transferencias_bancarias imagenes_transferencias_bancarias_pkey; Type: CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.imagenes_transferencias_bancarias
    ADD CONSTRAINT imagenes_transferencias_bancarias_pkey PRIMARY KEY (id);


--
-- Name: llamadas llamadas_pkey; Type: CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.llamadas
    ADD CONSTRAINT llamadas_pkey PRIMARY KEY (id);


--
-- Name: locales_proveedor locales_proveedor_codigo_local_key; Type: CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.locales_proveedor
    ADD CONSTRAINT locales_proveedor_codigo_local_key UNIQUE (codigo_local);


--
-- Name: locales_proveedor locales_proveedor_pkey; Type: CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.locales_proveedor
    ADD CONSTRAINT locales_proveedor_pkey PRIMARY KEY (id);


--
-- Name: log_actividad log_actividad_pkey; Type: CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.log_actividad
    ADD CONSTRAINT log_actividad_pkey PRIMARY KEY (id);


--
-- Name: mensajes mensajes_pkey; Type: CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.mensajes
    ADD CONSTRAINT mensajes_pkey PRIMARY KEY (id);


--
-- Name: notificaciones notificaciones_pkey; Type: CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.notificaciones
    ADD CONSTRAINT notificaciones_pkey PRIMARY KEY (id);


--
-- Name: ofertas ofertas_pkey; Type: CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.ofertas
    ADD CONSTRAINT ofertas_pkey PRIMARY KEY (id);


--
-- Name: ordenes ordenes_entrega_id_key; Type: CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.ordenes
    ADD CONSTRAINT ordenes_entrega_id_key UNIQUE (entrega_id);


--
-- Name: ordenes ordenes_pkey; Type: CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.ordenes
    ADD CONSTRAINT ordenes_pkey PRIMARY KEY (id);


--
-- Name: parroquias parroquias_pkey; Type: CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.parroquias
    ADD CONSTRAINT parroquias_pkey PRIMARY KEY (id);


--
-- Name: partners partners_codigo_partner_key; Type: CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.partners
    ADD CONSTRAINT partners_codigo_partner_key UNIQUE (codigo_partner);


--
-- Name: partners partners_pkey; Type: CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.partners
    ADD CONSTRAINT partners_pkey PRIMARY KEY (id);


--
-- Name: partners partners_ruc_key; Type: CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.partners
    ADD CONSTRAINT partners_ruc_key UNIQUE (ruc);


--
-- Name: password_resets password_resets_pkey; Type: CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.password_resets
    ADD CONSTRAINT password_resets_pkey PRIMARY KEY (id);


--
-- Name: password_resets password_resets_token_key; Type: CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.password_resets
    ADD CONSTRAINT password_resets_token_key UNIQUE (token);


--
-- Name: proveedor_categoria proveedor_categoria_pkey; Type: CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.proveedor_categoria
    ADD CONSTRAINT proveedor_categoria_pkey PRIMARY KEY (proveedor_id, categoria_id);


--
-- Name: proveedores proveedores_codigo_proveedor_key; Type: CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.proveedores
    ADD CONSTRAINT proveedores_codigo_proveedor_key UNIQUE (codigo_proveedor);


--
-- Name: proveedores proveedores_pkey; Type: CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.proveedores
    ADD CONSTRAINT proveedores_pkey PRIMARY KEY (id);


--
-- Name: proveedores proveedores_ruc_key; Type: CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.proveedores
    ADD CONSTRAINT proveedores_ruc_key UNIQUE (ruc);


--
-- Name: proveedores proveedores_usuario_id_key; Type: CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.proveedores
    ADD CONSTRAINT proveedores_usuario_id_key UNIQUE (usuario_id);


--
-- Name: provincias provincias_pkey; Type: CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.provincias
    ADD CONSTRAINT provincias_pkey PRIMARY KEY (id);


--
-- Name: recordatorios_entrega recordatorios_entrega_pkey; Type: CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.recordatorios_entrega
    ADD CONSTRAINT recordatorios_entrega_pkey PRIMARY KEY (id);


--
-- Name: refresh_tokens refresh_tokens_pkey; Type: CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.refresh_tokens
    ADD CONSTRAINT refresh_tokens_pkey PRIMARY KEY (id);


--
-- Name: refresh_tokens refresh_tokens_token_hash_key; Type: CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.refresh_tokens
    ADD CONSTRAINT refresh_tokens_token_hash_key UNIQUE (token_hash);


--
-- Name: sectores sectores_pkey; Type: CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.sectores
    ADD CONSTRAINT sectores_pkey PRIMARY KEY (id);


--
-- Name: solicitud_categoria solicitud_categoria_pkey; Type: CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.solicitud_categoria
    ADD CONSTRAINT solicitud_categoria_pkey PRIMARY KEY (solicitud_id, categoria_id);


--
-- Name: solicitudes_actualizacion_identidad solicitudes_actualizacion_identidad_pkey; Type: CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.solicitudes_actualizacion_identidad
    ADD CONSTRAINT solicitudes_actualizacion_identidad_pkey PRIMARY KEY (id);


--
-- Name: solicitudes solicitudes_pkey; Type: CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.solicitudes
    ADD CONSTRAINT solicitudes_pkey PRIMARY KEY (id);


--
-- Name: suscripciones suscripciones_pkey; Type: CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.suscripciones
    ADD CONSTRAINT suscripciones_pkey PRIMARY KEY (id);


--
-- Name: telefonos telefonos_pkey; Type: CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.telefonos
    ADD CONSTRAINT telefonos_pkey PRIMARY KEY (id);


--
-- Name: transacciones transacciones_orden_id_key; Type: CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.transacciones
    ADD CONSTRAINT transacciones_orden_id_key UNIQUE (orden_id);


--
-- Name: transacciones transacciones_pkey; Type: CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.transacciones
    ADD CONSTRAINT transacciones_pkey PRIMARY KEY (id);


--
-- Name: transferencias transferencias_pkey; Type: CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.transferencias
    ADD CONSTRAINT transferencias_pkey PRIMARY KEY (id);


--
-- Name: conversaciones uq_conversacion_oferta; Type: CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.conversaciones
    ADD CONSTRAINT uq_conversacion_oferta UNIQUE (oferta_id, cliente_id, proveedor_id);


--
-- Name: usuarios usuarios_email_key; Type: CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.usuarios
    ADD CONSTRAINT usuarios_email_key UNIQUE (email);


--
-- Name: usuarios usuarios_numero_dactilar_key; Type: CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.usuarios
    ADD CONSTRAINT usuarios_numero_dactilar_key UNIQUE (numero_dactilar);


--
-- Name: usuarios usuarios_pkey; Type: CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.usuarios
    ADD CONSTRAINT usuarios_pkey PRIMARY KEY (id);


--
-- Name: usuarios_roles usuarios_roles_pkey; Type: CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.usuarios_roles
    ADD CONSTRAINT usuarios_roles_pkey PRIMARY KEY (id);


--
-- Name: idx_calificaciones_app_transaccion_id; Type: INDEX; Schema: public; Owner: -
--

CREATE INDEX idx_calificaciones_app_transaccion_id ON public.calificaciones_app USING btree (transaccion_id);


--
-- Name: idx_calificaciones_transaccion_id; Type: INDEX; Schema: public; Owner: -
--

CREATE INDEX idx_calificaciones_transaccion_id ON public.calificaciones USING btree (transaccion_id);


--
-- Name: idx_categorias_orden; Type: INDEX; Schema: public; Owner: -
--

CREATE INDEX idx_categorias_orden ON public.categorias USING btree (orden);


--
-- Name: idx_categorias_sector; Type: INDEX; Schema: public; Owner: -
--

CREATE INDEX idx_categorias_sector ON public.categorias USING btree (sector_id);


--
-- Name: idx_clientes_direcciones_cliente_id; Type: INDEX; Schema: public; Owner: -
--

CREATE INDEX idx_clientes_direcciones_cliente_id ON public.clientes_direcciones USING btree (cliente_id);


--
-- Name: idx_clientes_direcciones_provincia_canton_parroquia; Type: INDEX; Schema: public; Owner: -
--

CREATE INDEX idx_clientes_direcciones_provincia_canton_parroquia ON public.clientes_direcciones USING btree (provincia_id, canton_id, parroquia_id);


--
-- Name: idx_conversaciones_cliente; Type: INDEX; Schema: public; Owner: -
--

CREATE INDEX idx_conversaciones_cliente ON public.conversaciones USING btree (cliente_id);


--
-- Name: idx_conversaciones_estado; Type: INDEX; Schema: public; Owner: -
--

CREATE INDEX idx_conversaciones_estado ON public.conversaciones USING btree (estado);


--
-- Name: idx_conversaciones_estado_updated; Type: INDEX; Schema: public; Owner: -
--

CREATE INDEX idx_conversaciones_estado_updated ON public.conversaciones USING btree (estado, updated_at);


--
-- Name: idx_conversaciones_oferta; Type: INDEX; Schema: public; Owner: -
--

CREATE INDEX idx_conversaciones_oferta ON public.conversaciones USING btree (oferta_id);


--
-- Name: idx_conversaciones_proveedor; Type: INDEX; Schema: public; Owner: -
--

CREATE INDEX idx_conversaciones_proveedor ON public.conversaciones USING btree (proveedor_id);


--
-- Name: idx_dispositivos_usuario_id; Type: INDEX; Schema: public; Owner: -
--

CREATE INDEX idx_dispositivos_usuario_id ON public.dispositivos_usuario USING btree (usuario_id);


--
-- Name: idx_documentos_solicitud_actualizacion; Type: INDEX; Schema: public; Owner: -
--

CREATE INDEX idx_documentos_solicitud_actualizacion ON public.documentos USING btree (solicitud_actualizacion_id) WHERE (solicitud_actualizacion_id IS NOT NULL);


--
-- Name: idx_email_pre_verification_code; Type: INDEX; Schema: public; Owner: -
--

CREATE INDEX idx_email_pre_verification_code ON public.email_pre_verification USING btree (verification_code);


--
-- Name: idx_email_pre_verification_email; Type: INDEX; Schema: public; Owner: -
--

CREATE INDEX idx_email_pre_verification_email ON public.email_pre_verification USING btree (email);


--
-- Name: idx_kpi_tiempo_ciclo_ciudad_categoria_categoria; Type: INDEX; Schema: public; Owner: -
--

CREATE INDEX idx_kpi_tiempo_ciclo_ciudad_categoria_categoria ON public.kpi_tiempo_ciclo_ciudad_categoria USING btree (categoria);


--
-- Name: idx_kpi_tiempo_ciclo_ciudad_categoria_ciudad; Type: INDEX; Schema: public; Owner: -
--

CREATE INDEX idx_kpi_tiempo_ciclo_ciudad_categoria_ciudad ON public.kpi_tiempo_ciclo_ciudad_categoria USING btree (ciudad);


--
-- Name: idx_kpi_tiempo_ciclo_semanal_semana; Type: INDEX; Schema: public; Owner: -
--

CREATE INDEX idx_kpi_tiempo_ciclo_semanal_semana ON public.kpi_tiempo_ciclo_semanal USING btree (semana_inicio);


--
-- Name: idx_llamadas_activas; Type: INDEX; Schema: public; Owner: -
--

CREATE INDEX idx_llamadas_activas ON public.llamadas USING btree (cliente_id, proveedor_id) WHERE (estado = ANY (ARRAY['calling'::public.estado_llamada, 'ringing'::public.estado_llamada, 'connecting'::public.estado_llamada, 'active'::public.estado_llamada]));


--
-- Name: idx_llamadas_cliente_id; Type: INDEX; Schema: public; Owner: -
--

CREATE INDEX idx_llamadas_cliente_id ON public.llamadas USING btree (cliente_id);


--
-- Name: idx_llamadas_proveedor_id; Type: INDEX; Schema: public; Owner: -
--

CREATE INDEX idx_llamadas_proveedor_id ON public.llamadas USING btree (proveedor_id);


--
-- Name: idx_mensajes_conversacion_enviado; Type: INDEX; Schema: public; Owner: -
--

CREATE INDEX idx_mensajes_conversacion_enviado ON public.mensajes USING btree (conversacion_id, enviado_at DESC);


--
-- Name: idx_mensajes_leido_at; Type: INDEX; Schema: public; Owner: -
--

CREATE INDEX idx_mensajes_leido_at ON public.mensajes USING btree (conversacion_id, leido_at) WHERE (leido_at IS NULL);


--
-- Name: idx_mensajes_remitente; Type: INDEX; Schema: public; Owner: -
--

CREATE INDEX idx_mensajes_remitente ON public.mensajes USING btree (remitente_id, remitente_tipo);


--
-- Name: idx_notificaciones_usuario_id; Type: INDEX; Schema: public; Owner: -
--

CREATE INDEX idx_notificaciones_usuario_id ON public.notificaciones USING btree (usuario_id);


--
-- Name: idx_notificaciones_usuario_unread; Type: INDEX; Schema: public; Owner: -
--

CREATE INDEX idx_notificaciones_usuario_unread ON public.notificaciones USING btree (usuario_id, is_read) WHERE (is_read = false);


--
-- Name: idx_pc_categoria; Type: INDEX; Schema: public; Owner: -
--

CREATE INDEX idx_pc_categoria ON public.proveedor_categoria USING btree (categoria_id);


--
-- Name: idx_pc_proveedor; Type: INDEX; Schema: public; Owner: -
--

CREATE INDEX idx_pc_proveedor ON public.proveedor_categoria USING btree (proveedor_id);


--
-- Name: idx_recordatorios_entrega_entrega_id; Type: INDEX; Schema: public; Owner: -
--

CREATE INDEX idx_recordatorios_entrega_entrega_id ON public.recordatorios_entrega USING btree (entrega_id);


--
-- Name: idx_recordatorios_entrega_enviado_at; Type: INDEX; Schema: public; Owner: -
--

CREATE INDEX idx_recordatorios_entrega_enviado_at ON public.recordatorios_entrega USING btree (enviado_at DESC);


--
-- Name: idx_recordatorios_entrega_usuario_id; Type: INDEX; Schema: public; Owner: -
--

CREATE INDEX idx_recordatorios_entrega_usuario_id ON public.recordatorios_entrega USING btree (usuario_id);


--
-- Name: idx_refresh_tokens_activos; Type: INDEX; Schema: public; Owner: -
--

CREATE INDEX idx_refresh_tokens_activos ON public.refresh_tokens USING btree (usuario_id, expires_at) WHERE (revoked_at IS NULL);


--
-- Name: idx_refresh_tokens_token_hash; Type: INDEX; Schema: public; Owner: -
--

CREATE INDEX idx_refresh_tokens_token_hash ON public.refresh_tokens USING btree (token_hash);


--
-- Name: idx_refresh_tokens_usuario_id; Type: INDEX; Schema: public; Owner: -
--

CREATE INDEX idx_refresh_tokens_usuario_id ON public.refresh_tokens USING btree (usuario_id);


--
-- Name: idx_sc_categoria; Type: INDEX; Schema: public; Owner: -
--

CREATE INDEX idx_sc_categoria ON public.solicitud_categoria USING btree (categoria_id);


--
-- Name: idx_sc_solicitud; Type: INDEX; Schema: public; Owner: -
--

CREATE INDEX idx_sc_solicitud ON public.solicitud_categoria USING btree (solicitud_id);


--
-- Name: idx_solicitudes_actualizacion_cliente; Type: INDEX; Schema: public; Owner: -
--

CREATE INDEX idx_solicitudes_actualizacion_cliente ON public.solicitudes_actualizacion_identidad USING btree (cliente_id);


--
-- Name: idx_solicitudes_actualizacion_estado; Type: INDEX; Schema: public; Owner: -
--

CREATE INDEX idx_solicitudes_actualizacion_estado ON public.solicitudes_actualizacion_identidad USING btree (estado);


--
-- Name: idx_solicitudes_actualizacion_proveedor; Type: INDEX; Schema: public; Owner: -
--

CREATE INDEX idx_solicitudes_actualizacion_proveedor ON public.solicitudes_actualizacion_identidad USING btree (proveedor_id);


--
-- Name: idx_solicitudes_categoria; Type: INDEX; Schema: public; Owner: -
--

CREATE INDEX idx_solicitudes_categoria ON public.solicitudes USING btree (categoria_id);


--
-- Name: idx_solicitudes_cliente_direccion_id; Type: INDEX; Schema: public; Owner: -
--

CREATE INDEX idx_solicitudes_cliente_direccion_id ON public.solicitudes USING btree (cliente_direccion_id);


--
-- Name: idx_usuarios_email_verification_code; Type: INDEX; Schema: public; Owner: -
--

CREATE INDEX idx_usuarios_email_verification_code ON public.usuarios USING btree (email_verification_code);


--
-- Name: idx_usuarios_email_verified; Type: INDEX; Schema: public; Owner: -
--

CREATE INDEX idx_usuarios_email_verified ON public.usuarios USING btree (email_verified);


--
-- Name: locales_proveedor_proveedor_id_codigo_local_idx; Type: INDEX; Schema: public; Owner: -
--

CREATE UNIQUE INDEX locales_proveedor_proveedor_id_codigo_local_idx ON public.locales_proveedor USING btree (proveedor_id, codigo_local);


--
-- Name: uidx_recordatorios_entrega_window; Type: INDEX; Schema: public; Owner: -
--

CREATE UNIQUE INDEX uidx_recordatorios_entrega_window ON public.recordatorios_entrega USING btree (entrega_id, destinatario, tipo_recordatorio, ventana_inicio);


--
-- Name: uq_calificaciones_app_usuario_transaccion; Type: INDEX; Schema: public; Owner: -
--

CREATE UNIQUE INDEX uq_calificaciones_app_usuario_transaccion ON public.calificaciones_app USING btree (usuario_id, transaccion_id) WHERE (transaccion_id IS NOT NULL);


--
-- Name: uq_calificaciones_evaluador_transaccion; Type: INDEX; Schema: public; Owner: -
--

CREATE UNIQUE INDEX uq_calificaciones_evaluador_transaccion ON public.calificaciones USING btree (evaluador_id, transaccion_id);


--
-- Name: uq_categorias_sector_nombre; Type: INDEX; Schema: public; Owner: -
--

CREATE UNIQUE INDEX uq_categorias_sector_nombre ON public.categorias USING btree (sector_id, nombre);


--
-- Name: uq_clientes_direcciones_principal_por_cliente; Type: INDEX; Schema: public; Owner: -
--

CREATE UNIQUE INDEX uq_clientes_direcciones_principal_por_cliente ON public.clientes_direcciones USING btree (cliente_id) WHERE (es_principal = true);


--
-- Name: uq_clientes_numero_identificacion; Type: INDEX; Schema: public; Owner: -
--

CREATE UNIQUE INDEX uq_clientes_numero_identificacion ON public.clientes USING btree (numero_identificacion);


--
-- Name: uq_dispositivos_fcm_token; Type: INDEX; Schema: public; Owner: -
--

CREATE UNIQUE INDEX uq_dispositivos_fcm_token ON public.dispositivos_usuario USING btree (fcm_token);


--
-- Name: uq_llamadas_call_id; Type: INDEX; Schema: public; Owner: -
--

CREATE UNIQUE INDEX uq_llamadas_call_id ON public.llamadas USING btree (call_id);


--
-- Name: uq_sectores_nombre; Type: INDEX; Schema: public; Owner: -
--

CREATE UNIQUE INDEX uq_sectores_nombre ON public.sectores USING btree (nombre);


--
-- Name: usuarios_roles_usuario_id_rol_idx; Type: INDEX; Schema: public; Owner: -
--

CREATE UNIQUE INDEX usuarios_roles_usuario_id_rol_idx ON public.usuarios_roles USING btree (usuario_id, rol);


--
-- Name: ux_entregas_transaccion_id; Type: INDEX; Schema: public; Owner: -
--

CREATE UNIQUE INDEX ux_entregas_transaccion_id ON public.entregas USING btree (transaccion_id) WHERE (transaccion_id IS NOT NULL);


--
-- Name: proveedores tr_normalizar_ruc_proveedores; Type: TRIGGER; Schema: public; Owner: -
--

CREATE TRIGGER tr_normalizar_ruc_proveedores BEFORE INSERT OR UPDATE ON public.proveedores FOR EACH ROW EXECUTE FUNCTION public.fn_agregar_sufijo_ruc();


--
-- Name: calificaciones_app calificaciones_app_transaccion_id_fkey; Type: FK CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.calificaciones_app
    ADD CONSTRAINT calificaciones_app_transaccion_id_fkey FOREIGN KEY (transaccion_id) REFERENCES public.transacciones(id);


--
-- Name: calificaciones_app calificaciones_app_usuario_id_fkey; Type: FK CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.calificaciones_app
    ADD CONSTRAINT calificaciones_app_usuario_id_fkey FOREIGN KEY (usuario_id) REFERENCES public.usuarios(id);


--
-- Name: calificaciones calificaciones_evaluado_id_fkey; Type: FK CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.calificaciones
    ADD CONSTRAINT calificaciones_evaluado_id_fkey FOREIGN KEY (evaluado_id) REFERENCES public.usuarios(id);


--
-- Name: calificaciones calificaciones_evaluador_id_fkey; Type: FK CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.calificaciones
    ADD CONSTRAINT calificaciones_evaluador_id_fkey FOREIGN KEY (evaluador_id) REFERENCES public.usuarios(id);


--
-- Name: calificaciones calificaciones_transaccion_id_fkey; Type: FK CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.calificaciones
    ADD CONSTRAINT calificaciones_transaccion_id_fkey FOREIGN KEY (transaccion_id) REFERENCES public.transacciones(id);


--
-- Name: cantones cantones_provincia_id_fkey; Type: FK CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.cantones
    ADD CONSTRAINT cantones_provincia_id_fkey FOREIGN KEY (provincia_id) REFERENCES public.provincias(id);


--
-- Name: categorias categorias_sector_id_fkey; Type: FK CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.categorias
    ADD CONSTRAINT categorias_sector_id_fkey FOREIGN KEY (sector_id) REFERENCES public.sectores(id) ON DELETE RESTRICT;


--
-- Name: clientes clientes_usuario_id_fkey; Type: FK CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.clientes
    ADD CONSTRAINT clientes_usuario_id_fkey FOREIGN KEY (usuario_id) REFERENCES public.usuarios(id);


--
-- Name: conversaciones conversaciones_cliente_id_fkey; Type: FK CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.conversaciones
    ADD CONSTRAINT conversaciones_cliente_id_fkey FOREIGN KEY (cliente_id) REFERENCES public.clientes(id) ON DELETE CASCADE;


--
-- Name: conversaciones conversaciones_oferta_id_fkey; Type: FK CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.conversaciones
    ADD CONSTRAINT conversaciones_oferta_id_fkey FOREIGN KEY (oferta_id) REFERENCES public.ofertas(id) ON DELETE CASCADE;


--
-- Name: conversaciones conversaciones_proveedor_id_fkey; Type: FK CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.conversaciones
    ADD CONSTRAINT conversaciones_proveedor_id_fkey FOREIGN KEY (proveedor_id) REFERENCES public.proveedores(id) ON DELETE CASCADE;


--
-- Name: cuentas cuentas_banco_id_fkey; Type: FK CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.cuentas
    ADD CONSTRAINT cuentas_banco_id_fkey FOREIGN KEY (banco_id) REFERENCES public.bancos(id);


--
-- Name: cuentas cuentas_usuario_id_fkey; Type: FK CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.cuentas
    ADD CONSTRAINT cuentas_usuario_id_fkey FOREIGN KEY (usuario_id) REFERENCES public.usuarios(id);


--
-- Name: detalles_oferta detalles_oferta_oferta_id_fkey; Type: FK CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.detalles_oferta
    ADD CONSTRAINT detalles_oferta_oferta_id_fkey FOREIGN KEY (oferta_id) REFERENCES public.ofertas(id);


--
-- Name: direcciones direcciones_canton_id_fkey; Type: FK CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.direcciones
    ADD CONSTRAINT direcciones_canton_id_fkey FOREIGN KEY (canton_id) REFERENCES public.cantones(id);


--
-- Name: direcciones direcciones_cliente_id_fkey; Type: FK CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.direcciones
    ADD CONSTRAINT direcciones_cliente_id_fkey FOREIGN KEY (cliente_id) REFERENCES public.clientes(id);


--
-- Name: direcciones direcciones_local_proveedor_id_fkey; Type: FK CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.direcciones
    ADD CONSTRAINT direcciones_local_proveedor_id_fkey FOREIGN KEY (local_proveedor_id) REFERENCES public.locales_proveedor(id);


--
-- Name: direcciones direcciones_parroquia_id_fkey; Type: FK CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.direcciones
    ADD CONSTRAINT direcciones_parroquia_id_fkey FOREIGN KEY (parroquia_id) REFERENCES public.parroquias(id);


--
-- Name: direcciones direcciones_partner_id_fkey; Type: FK CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.direcciones
    ADD CONSTRAINT direcciones_partner_id_fkey FOREIGN KEY (partner_id) REFERENCES public.partners(id);


--
-- Name: direcciones direcciones_proveedor_id_fkey; Type: FK CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.direcciones
    ADD CONSTRAINT direcciones_proveedor_id_fkey FOREIGN KEY (proveedor_id) REFERENCES public.proveedores(id);


--
-- Name: direcciones direcciones_provincia_id_fkey; Type: FK CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.direcciones
    ADD CONSTRAINT direcciones_provincia_id_fkey FOREIGN KEY (provincia_id) REFERENCES public.provincias(id);


--
-- Name: dispositivos_usuario dispositivos_usuario_usuario_id_fkey; Type: FK CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.dispositivos_usuario
    ADD CONSTRAINT dispositivos_usuario_usuario_id_fkey FOREIGN KEY (usuario_id) REFERENCES public.usuarios(id) ON DELETE CASCADE;


--
-- Name: documentos documentos_partner_id_fkey; Type: FK CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.documentos
    ADD CONSTRAINT documentos_partner_id_fkey FOREIGN KEY (partner_id) REFERENCES public.partners(id);


--
-- Name: documentos documentos_proveedor_id_fkey; Type: FK CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.documentos
    ADD CONSTRAINT documentos_proveedor_id_fkey FOREIGN KEY (proveedor_id) REFERENCES public.proveedores(id);


--
-- Name: documentos documentos_solicitud_actualizacion_id_fkey; Type: FK CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.documentos
    ADD CONSTRAINT documentos_solicitud_actualizacion_id_fkey FOREIGN KEY (solicitud_actualizacion_id) REFERENCES public.solicitudes_actualizacion_identidad(id) ON DELETE SET NULL;


--
-- Name: documentos documentos_verificado_por_fkey; Type: FK CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.documentos
    ADD CONSTRAINT documentos_verificado_por_fkey FOREIGN KEY (verificado_por) REFERENCES public.usuarios(id);


--
-- Name: entregas entregas_transaccion_id_fkey; Type: FK CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.entregas
    ADD CONSTRAINT entregas_transaccion_id_fkey FOREIGN KEY (transaccion_id) REFERENCES public.transacciones(id);


--
-- Name: clientes_direcciones fk_clientes_direcciones_canton; Type: FK CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.clientes_direcciones
    ADD CONSTRAINT fk_clientes_direcciones_canton FOREIGN KEY (canton_id) REFERENCES public.cantones(id);


--
-- Name: clientes_direcciones fk_clientes_direcciones_cliente; Type: FK CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.clientes_direcciones
    ADD CONSTRAINT fk_clientes_direcciones_cliente FOREIGN KEY (cliente_id) REFERENCES public.clientes(id) ON DELETE CASCADE;


--
-- Name: clientes_direcciones fk_clientes_direcciones_parroquia; Type: FK CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.clientes_direcciones
    ADD CONSTRAINT fk_clientes_direcciones_parroquia FOREIGN KEY (parroquia_id) REFERENCES public.parroquias(id);


--
-- Name: clientes_direcciones fk_clientes_direcciones_provincia; Type: FK CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.clientes_direcciones
    ADD CONSTRAINT fk_clientes_direcciones_provincia FOREIGN KEY (provincia_id) REFERENCES public.provincias(id);


--
-- Name: clientes fk_clientes_foto_perfil; Type: FK CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.clientes
    ADD CONSTRAINT fk_clientes_foto_perfil FOREIGN KEY (foto_perfil_id) REFERENCES public.imagenes(id);


--
-- Name: documentos fk_documentos_cliente; Type: FK CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.documentos
    ADD CONSTRAINT fk_documentos_cliente FOREIGN KEY (cliente_id) REFERENCES public.clientes(id);


--
-- Name: ofertas fk_ofertas_imagen; Type: FK CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.ofertas
    ADD CONSTRAINT fk_ofertas_imagen FOREIGN KEY (imagen_id) REFERENCES public.imagenes_oferta(id);


--
-- Name: proveedores fk_proveedores_foto_perfil; Type: FK CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.proveedores
    ADD CONSTRAINT fk_proveedores_foto_perfil FOREIGN KEY (foto_perfil_id) REFERENCES public.imagenes(id);


--
-- Name: solicitudes fk_solicitudes_categoria; Type: FK CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.solicitudes
    ADD CONSTRAINT fk_solicitudes_categoria FOREIGN KEY (categoria_id) REFERENCES public.categorias(id) ON DELETE SET NULL;


--
-- Name: solicitudes fk_solicitudes_cliente_direccion; Type: FK CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.solicitudes
    ADD CONSTRAINT fk_solicitudes_cliente_direccion FOREIGN KEY (cliente_direccion_id) REFERENCES public.clientes_direcciones(id) ON DELETE RESTRICT;


--
-- Name: imagenes_transferencias_bancarias imagenes_transferencias_bancarias_transaccion_id_fkey; Type: FK CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.imagenes_transferencias_bancarias
    ADD CONSTRAINT imagenes_transferencias_bancarias_transaccion_id_fkey FOREIGN KEY (transaccion_id) REFERENCES public.transacciones(id) ON DELETE SET NULL;


--
-- Name: llamadas llamadas_chat_mensaje_id_fkey; Type: FK CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.llamadas
    ADD CONSTRAINT llamadas_chat_mensaje_id_fkey FOREIGN KEY (chat_mensaje_id) REFERENCES public.mensajes(id) ON DELETE SET NULL;


--
-- Name: llamadas llamadas_cliente_id_fkey; Type: FK CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.llamadas
    ADD CONSTRAINT llamadas_cliente_id_fkey FOREIGN KEY (cliente_id) REFERENCES public.clientes(id);


--
-- Name: llamadas llamadas_conversacion_id_fkey; Type: FK CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.llamadas
    ADD CONSTRAINT llamadas_conversacion_id_fkey FOREIGN KEY (conversacion_id) REFERENCES public.conversaciones(id) ON DELETE SET NULL;


--
-- Name: llamadas llamadas_dispositivo_respondio_id_fkey; Type: FK CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.llamadas
    ADD CONSTRAINT llamadas_dispositivo_respondio_id_fkey FOREIGN KEY (dispositivo_respondio_id) REFERENCES public.dispositivos_usuario(id) ON DELETE SET NULL;


--
-- Name: llamadas llamadas_proveedor_id_fkey; Type: FK CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.llamadas
    ADD CONSTRAINT llamadas_proveedor_id_fkey FOREIGN KEY (proveedor_id) REFERENCES public.proveedores(id);


--
-- Name: locales_proveedor locales_proveedor_matriz_id_fkey; Type: FK CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.locales_proveedor
    ADD CONSTRAINT locales_proveedor_matriz_id_fkey FOREIGN KEY (matriz_id) REFERENCES public.locales_proveedor(id);


--
-- Name: locales_proveedor locales_proveedor_proveedor_id_fkey; Type: FK CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.locales_proveedor
    ADD CONSTRAINT locales_proveedor_proveedor_id_fkey FOREIGN KEY (proveedor_id) REFERENCES public.proveedores(id);


--
-- Name: log_actividad log_actividad_usuario_id_fkey; Type: FK CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.log_actividad
    ADD CONSTRAINT log_actividad_usuario_id_fkey FOREIGN KEY (usuario_id) REFERENCES public.usuarios(id);


--
-- Name: mensajes mensajes_conversacion_id_fkey; Type: FK CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.mensajes
    ADD CONSTRAINT mensajes_conversacion_id_fkey FOREIGN KEY (conversacion_id) REFERENCES public.conversaciones(id) ON DELETE CASCADE;


--
-- Name: notificaciones notificaciones_usuario_id_fkey; Type: FK CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.notificaciones
    ADD CONSTRAINT notificaciones_usuario_id_fkey FOREIGN KEY (usuario_id) REFERENCES public.usuarios(id) ON DELETE CASCADE;


--
-- Name: ofertas ofertas_local_id_fkey; Type: FK CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.ofertas
    ADD CONSTRAINT ofertas_local_id_fkey FOREIGN KEY (local_id) REFERENCES public.locales_proveedor(id);


--
-- Name: ofertas ofertas_proveedor_id_fkey; Type: FK CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.ofertas
    ADD CONSTRAINT ofertas_proveedor_id_fkey FOREIGN KEY (proveedor_id) REFERENCES public.proveedores(id);


--
-- Name: ofertas ofertas_solicitud_id_fkey; Type: FK CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.ofertas
    ADD CONSTRAINT ofertas_solicitud_id_fkey FOREIGN KEY (solicitud_id) REFERENCES public.solicitudes(id);


--
-- Name: ordenes ordenes_cliente_id_fkey; Type: FK CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.ordenes
    ADD CONSTRAINT ordenes_cliente_id_fkey FOREIGN KEY (cliente_id) REFERENCES public.clientes(id);


--
-- Name: ordenes ordenes_entrega_id_fkey; Type: FK CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.ordenes
    ADD CONSTRAINT ordenes_entrega_id_fkey FOREIGN KEY (entrega_id) REFERENCES public.entregas(id);


--
-- Name: ordenes ordenes_oferta_id_fkey; Type: FK CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.ordenes
    ADD CONSTRAINT ordenes_oferta_id_fkey FOREIGN KEY (oferta_id) REFERENCES public.ofertas(id);


--
-- Name: ordenes ordenes_proveedor_id_fkey; Type: FK CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.ordenes
    ADD CONSTRAINT ordenes_proveedor_id_fkey FOREIGN KEY (proveedor_id) REFERENCES public.proveedores(id);


--
-- Name: ordenes ordenes_solicitud_id_fkey; Type: FK CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.ordenes
    ADD CONSTRAINT ordenes_solicitud_id_fkey FOREIGN KEY (solicitud_id) REFERENCES public.solicitudes(id);


--
-- Name: ordenes ordenes_transaccion_id_fkey; Type: FK CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.ordenes
    ADD CONSTRAINT ordenes_transaccion_id_fkey FOREIGN KEY (transaccion_id) REFERENCES public.transacciones(id) ON UPDATE CASCADE ON DELETE SET NULL DEFERRABLE INITIALLY DEFERRED;


--
-- Name: parroquias parroquias_canton_id_fkey; Type: FK CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.parroquias
    ADD CONSTRAINT parroquias_canton_id_fkey FOREIGN KEY (canton_id) REFERENCES public.cantones(id);


--
-- Name: partners partners_verificado_por_fkey; Type: FK CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.partners
    ADD CONSTRAINT partners_verificado_por_fkey FOREIGN KEY (verificado_por) REFERENCES public.usuarios(id);


--
-- Name: password_resets password_resets_usuario_id_fkey; Type: FK CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.password_resets
    ADD CONSTRAINT password_resets_usuario_id_fkey FOREIGN KEY (usuario_id) REFERENCES public.usuarios(id);


--
-- Name: proveedor_categoria proveedor_categoria_categoria_id_fkey; Type: FK CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.proveedor_categoria
    ADD CONSTRAINT proveedor_categoria_categoria_id_fkey FOREIGN KEY (categoria_id) REFERENCES public.categorias(id) ON DELETE CASCADE;


--
-- Name: proveedor_categoria proveedor_categoria_proveedor_id_fkey; Type: FK CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.proveedor_categoria
    ADD CONSTRAINT proveedor_categoria_proveedor_id_fkey FOREIGN KEY (proveedor_id) REFERENCES public.proveedores(id) ON DELETE CASCADE;


--
-- Name: proveedores proveedores_usuario_id_fkey; Type: FK CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.proveedores
    ADD CONSTRAINT proveedores_usuario_id_fkey FOREIGN KEY (usuario_id) REFERENCES public.usuarios(id);


--
-- Name: proveedores proveedores_verificado_por_fkey; Type: FK CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.proveedores
    ADD CONSTRAINT proveedores_verificado_por_fkey FOREIGN KEY (verificado_por) REFERENCES public.usuarios(id);


--
-- Name: recordatorios_entrega recordatorios_entrega_entrega_id_fkey; Type: FK CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.recordatorios_entrega
    ADD CONSTRAINT recordatorios_entrega_entrega_id_fkey FOREIGN KEY (entrega_id) REFERENCES public.entregas(id) ON DELETE CASCADE;


--
-- Name: recordatorios_entrega recordatorios_entrega_transaccion_id_fkey; Type: FK CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.recordatorios_entrega
    ADD CONSTRAINT recordatorios_entrega_transaccion_id_fkey FOREIGN KEY (transaccion_id) REFERENCES public.transacciones(id) ON DELETE SET NULL;


--
-- Name: recordatorios_entrega recordatorios_entrega_usuario_id_fkey; Type: FK CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.recordatorios_entrega
    ADD CONSTRAINT recordatorios_entrega_usuario_id_fkey FOREIGN KEY (usuario_id) REFERENCES public.usuarios(id) ON DELETE CASCADE;


--
-- Name: refresh_tokens refresh_tokens_usuario_id_fkey; Type: FK CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.refresh_tokens
    ADD CONSTRAINT refresh_tokens_usuario_id_fkey FOREIGN KEY (usuario_id) REFERENCES public.usuarios(id) ON DELETE CASCADE;


--
-- Name: solicitud_categoria solicitud_categoria_categoria_id_fkey; Type: FK CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.solicitud_categoria
    ADD CONSTRAINT solicitud_categoria_categoria_id_fkey FOREIGN KEY (categoria_id) REFERENCES public.categorias(id) ON DELETE CASCADE;


--
-- Name: solicitud_categoria solicitud_categoria_solicitud_id_fkey; Type: FK CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.solicitud_categoria
    ADD CONSTRAINT solicitud_categoria_solicitud_id_fkey FOREIGN KEY (solicitud_id) REFERENCES public.solicitudes(id) ON DELETE CASCADE;


--
-- Name: solicitudes_actualizacion_identidad solicitudes_actualizacion_identidad_cliente_id_fkey; Type: FK CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.solicitudes_actualizacion_identidad
    ADD CONSTRAINT solicitudes_actualizacion_identidad_cliente_id_fkey FOREIGN KEY (cliente_id) REFERENCES public.clientes(id) ON DELETE CASCADE;


--
-- Name: solicitudes_actualizacion_identidad solicitudes_actualizacion_identidad_proveedor_id_fkey; Type: FK CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.solicitudes_actualizacion_identidad
    ADD CONSTRAINT solicitudes_actualizacion_identidad_proveedor_id_fkey FOREIGN KEY (proveedor_id) REFERENCES public.proveedores(id) ON DELETE CASCADE;


--
-- Name: solicitudes_actualizacion_identidad solicitudes_actualizacion_identidad_revisado_por_fkey; Type: FK CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.solicitudes_actualizacion_identidad
    ADD CONSTRAINT solicitudes_actualizacion_identidad_revisado_por_fkey FOREIGN KEY (revisado_por) REFERENCES public.usuarios(id);


--
-- Name: solicitudes solicitudes_cliente_id_fkey; Type: FK CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.solicitudes
    ADD CONSTRAINT solicitudes_cliente_id_fkey FOREIGN KEY (cliente_id) REFERENCES public.clientes(id);


--
-- Name: solicitudes solicitudes_imagen_id_fkey; Type: FK CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.solicitudes
    ADD CONSTRAINT solicitudes_imagen_id_fkey FOREIGN KEY (imagen_id) REFERENCES public.imagenes_solicitudes(id);


--
-- Name: suscripciones suscripciones_proveedor_id_fkey; Type: FK CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.suscripciones
    ADD CONSTRAINT suscripciones_proveedor_id_fkey FOREIGN KEY (proveedor_id) REFERENCES public.proveedores(id);


--
-- Name: telefonos telefonos_cliente_id_fkey; Type: FK CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.telefonos
    ADD CONSTRAINT telefonos_cliente_id_fkey FOREIGN KEY (cliente_id) REFERENCES public.clientes(id);


--
-- Name: telefonos telefonos_local_proveedor_id_fkey; Type: FK CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.telefonos
    ADD CONSTRAINT telefonos_local_proveedor_id_fkey FOREIGN KEY (local_proveedor_id) REFERENCES public.locales_proveedor(id);


--
-- Name: telefonos telefonos_partner_id_fkey; Type: FK CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.telefonos
    ADD CONSTRAINT telefonos_partner_id_fkey FOREIGN KEY (partner_id) REFERENCES public.partners(id);


--
-- Name: telefonos telefonos_proveedor_id_fkey; Type: FK CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.telefonos
    ADD CONSTRAINT telefonos_proveedor_id_fkey FOREIGN KEY (proveedor_id) REFERENCES public.proveedores(id);


--
-- Name: transacciones transacciones_cliente_id_fkey; Type: FK CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.transacciones
    ADD CONSTRAINT transacciones_cliente_id_fkey FOREIGN KEY (cliente_id) REFERENCES public.clientes(id);


--
-- Name: transacciones transacciones_orden_id_fkey; Type: FK CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.transacciones
    ADD CONSTRAINT transacciones_orden_id_fkey FOREIGN KEY (orden_id) REFERENCES public.ofertas(id) ON UPDATE CASCADE ON DELETE SET NULL DEFERRABLE INITIALLY DEFERRED;


--
-- Name: transacciones transacciones_proveedor_id_fkey; Type: FK CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.transacciones
    ADD CONSTRAINT transacciones_proveedor_id_fkey FOREIGN KEY (proveedor_id) REFERENCES public.proveedores(id);


--
-- Name: transferencias transferencias_cuenta_destino_fkey; Type: FK CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.transferencias
    ADD CONSTRAINT transferencias_cuenta_destino_fkey FOREIGN KEY (cuenta_destino_id) REFERENCES public.cuentas(id);


--
-- Name: transferencias transferencias_cuenta_origen_fkey; Type: FK CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.transferencias
    ADD CONSTRAINT transferencias_cuenta_origen_fkey FOREIGN KEY (cuenta_origen_id) REFERENCES public.cuentas(id);


--
-- Name: transferencias transferencias_transaccion_id_fkey; Type: FK CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.transferencias
    ADD CONSTRAINT transferencias_transaccion_id_fkey FOREIGN KEY (transaccion_id) REFERENCES public.transacciones(id);


--
-- Name: usuarios_roles usuarios_roles_usuario_id_fkey; Type: FK CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.usuarios_roles
    ADD CONSTRAINT usuarios_roles_usuario_id_fkey FOREIGN KEY (usuario_id) REFERENCES public.usuarios(id);


--
-- PostgreSQL database dump complete
--

\unrestrict w6eANXjcpEAPmNXhl1XhVfqR3WPEzkvjxM5XfHKJ2Ka4cm0QteZoQeC8pqvXc8Y
