package com.serlogin.api.flota.shared;

import org.junit.jupiter.api.extension.ConditionEvaluationResult;
import org.junit.jupiter.api.extension.ExecutionCondition;
import org.junit.jupiter.api.extension.ExtensionContext;

import java.sql.Connection;
import java.sql.DriverManager;

/**
 * Omite las pruebas de integración si la base local de docker compose no responde (en vez de fallar).
 * Se evalúa antes de que Spring arme su contexto. Misma configuración que la API: DB_URL, DB_USER, DB_PASSWORD.
 */
public class BaseLocalDisponible implements ExecutionCondition {

    @Override
    public ConditionEvaluationResult evaluateExecutionCondition(ExtensionContext contexto) {
        String url = System.getenv().getOrDefault("DB_URL", "jdbc:postgresql://127.0.0.1:5434/flota_dev");
        String usuario = System.getenv().getOrDefault("DB_USER", "serlogin_app");
        String clave = System.getenv().getOrDefault("DB_PASSWORD", "serlogin_app_local");
        DriverManager.setLoginTimeout(3);
        try (Connection c = DriverManager.getConnection(url, usuario, clave)) {
            return c.isValid(2)
                    ? ConditionEvaluationResult.enabled("Base local disponible")
                    : ConditionEvaluationResult.disabled("La base local no responde");
        } catch (Exception e) {
            return ConditionEvaluationResult.disabled("Base local no disponible (docker compose up -d): " + e.getMessage());
        }
    }
}
