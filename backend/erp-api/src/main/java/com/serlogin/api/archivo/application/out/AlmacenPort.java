package com.serlogin.api.archivo.application.out;

import java.io.InputStream;

/** Dónde quedan los bytes (disco local hoy; un almacén de objetos después). Devuelve la clave para recuperarlos. */
public interface AlmacenPort {

    String guardar(long orgId, String entidad, String extension, byte[] contenido);

    InputStream abrir(String clave);

    void borrar(String clave);
}
