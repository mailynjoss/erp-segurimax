package com.serlogin.api.archivo.domain;

import com.serlogin.api.flota.shared.domain.exceptions.ValidationException;

import java.util.Arrays;

/**
 * Formatos aceptados: fotos (JPEG, PNG, WebP) y PDF. El tipo se decide por los primeros bytes del archivo (su firma),
 * no por la extensión ni por lo que diga el navegador: un ejecutable renombrado a .jpg se rechaza.
 */
public enum TipoContenido {
    JPEG("image/jpeg", "jpg"),
    PNG("image/png", "png"),
    WEBP("image/webp", "webp"),
    PDF("application/pdf", "pdf");

    private final String mime;
    private final String extension;

    TipoContenido(String mime, String extension) {
        this.mime = mime;
        this.extension = extension;
    }

    public String mime() {
        return mime;
    }

    public String extension() {
        return extension;
    }

    public boolean esImagen() {
        return this != PDF;
    }

    public static TipoContenido detectar(byte[] inicio) {
        if (inicio == null || inicio.length < 12) {
            throw new ValidationException("El archivo está vacío o es demasiado pequeño");
        }
        if ((inicio[0] & 0xFF) == 0xFF && (inicio[1] & 0xFF) == 0xD8 && (inicio[2] & 0xFF) == 0xFF) {
            return JPEG;
        }
        if (Arrays.equals(Arrays.copyOf(inicio, 8), new byte[]{(byte) 0x89, 'P', 'N', 'G', 0x0D, 0x0A, 0x1A, 0x0A})) {
            return PNG;
        }
        if (inicio[0] == 'R' && inicio[1] == 'I' && inicio[2] == 'F' && inicio[3] == 'F'
                && inicio[8] == 'W' && inicio[9] == 'E' && inicio[10] == 'B' && inicio[11] == 'P') {
            return WEBP;
        }
        if (inicio[0] == '%' && inicio[1] == 'P' && inicio[2] == 'D' && inicio[3] == 'F' && inicio[4] == '-') {
            return PDF;
        }
        throw new ValidationException("Formato no admitido: solo fotos JPEG, PNG o WebP y documentos PDF");
    }
}
