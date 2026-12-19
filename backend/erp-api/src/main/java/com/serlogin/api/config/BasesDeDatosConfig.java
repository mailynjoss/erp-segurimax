package com.serlogin.api.config;

import com.zaxxer.hikari.HikariDataSource;
import org.springframework.beans.factory.annotation.Qualifier;
import org.springframework.boot.context.properties.ConfigurationProperties;
import org.springframework.context.annotation.Bean;
import org.springframework.context.annotation.Configuration;
import org.springframework.context.annotation.Primary;
import org.springframework.jdbc.core.simple.JdbcClient;
import org.springframework.jdbc.datasource.DataSourceTransactionManager;
import org.springframework.transaction.support.TransactionTemplate;

import javax.sql.DataSource;

/**
 * Dos bases en el mismo servidor:
 * <ul>
 *   <li><b>serlogin_erp</b> (principal): el negocio. La usan JPA (dominios de flota) y JdbcClient (inventario,
 *       órdenes, archivos). Rol {@code serlogin_app}, sin superusuario, con seguridad por fila.</li>
 *   <li><b>serlogin_central</b>: identidad, roles y tokens. Solo la usa el módulo de acceso, con el rol
 *       {@code central_api}, por JdbcClient y su propio TransactionTemplate.</li>
 * </ul>
 * Se declaran a mano porque con dos DataSource Spring Boot no arma ninguno solo.
 */
@Configuration
public class BasesDeDatosConfig {

    @Bean
    @Primary
    @ConfigurationProperties("erp.datasource")
    public HikariDataSource erpDataSource() {
        HikariDataSource ds = new HikariDataSource();
        ds.setPoolName("erp");
        return ds;
    }

    @Bean
    @ConfigurationProperties("central.datasource")
    public HikariDataSource centralDataSource() {
        HikariDataSource ds = new HikariDataSource();
        ds.setPoolName("central");
        return ds;
    }

    /** JdbcClient de serlogin_erp. Se declara a mano: al existir el de central, Spring Boot ya no crea ninguno. */
    @Bean
    @Primary
    public JdbcClient erpJdbc(DataSource erp) {
        return JdbcClient.create(erp);
    }

    @Bean
    @Qualifier("central")
    public JdbcClient centralJdbc(@Qualifier("centralDataSource") DataSource central) {
        return JdbcClient.create(central);
    }

    /** Transacciones de serlogin_central: el contexto (app.org_id) es local a la transacción. */
    @Bean
    @Qualifier("central")
    public TransactionTemplate centralTx(@Qualifier("centralDataSource") DataSource central) {
        return new TransactionTemplate(new DataSourceTransactionManager(central));
    }
}
