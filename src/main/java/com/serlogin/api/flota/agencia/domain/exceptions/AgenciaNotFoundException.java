package com.serlogin.api.flota.agencia.domain.exceptions;

public class AgenciaNotFoundException extends RuntimeException {
  public AgenciaNotFoundException(String message) {
    super(message);
  }
}
