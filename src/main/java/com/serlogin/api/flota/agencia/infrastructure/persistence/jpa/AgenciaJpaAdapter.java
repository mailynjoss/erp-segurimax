package com.serlogin.api.flota.agencia.infrastructure.persistence.jpa;

import com.serlogin.api.flota.agencia.application.out.AgenciaRepositoryPort;
import com.serlogin.api.flota.agencia.domain.Agencia;
import com.serlogin.api.flota.agencia.domain.exceptions.AgenciaConflictException;
import com.serlogin.api.flota.agencia.domain.exceptions.AgenciaInvalidException;
import com.serlogin.api.flota.agencia.domain.exceptions.AgenciaNotFoundException;
import com.serlogin.api.flota.agencia.infrastructure.persistence.jpa.entity.AgenciaJpaEntity;
import com.serlogin.api.flota.agencia.infrastructure.persistence.jpa.repository.AgenciaJpaRepository;
import com.serlogin.api.flota.shared.application.Contexto;
import com.serlogin.api.flota.shared.infrastructure.jpa.ContextoJpa;
import jakarta.persistence.EntityManager;
import org.springframework.dao.DataAccessException;
import org.springframework.stereotype.Component;
import org.springframework.transaction.annotation.Transactional;

import java.math.BigDecimal;
import java.math.RoundingMode;
import java.sql.SQLException;
import java.util.List;
import java.util.Optional;

/**
 * Implementa el puerto de agencia con JPA (igual que los JpaAdapter de Kumbria): convierte entre el dominio y
 * la entidad, delega en el repositorio y traduce los errores de la base a errores de dominio. Cada operación
 * es una transacción que declara primero la cooperativa (app.org_id) para que la seguridad por fila filtre.
 */
@Component
public class AgenciaJpaAdapter implements AgenciaRepositoryPort {

    // La latitud y la longitud son NUMERIC(9,6): se redondea igual que la base para devolver lo que quedó guardado.
    private static final int DECIMALES = 6;

    private final AgenciaJpaRepository repository;
    private final EntityManager entityManager;

    public AgenciaJpaAdapter(AgenciaJpaRepository repository, EntityManager entityManager) {
        this.repository = repository;
        this.entityManager = entityManager;
    }

    // Guarda la agencia: inserta si es nueva y actualiza si ya tiene id.
    @Override
    @Transactional
    public Agencia save(Contexto contexto, Agencia agencia) {
        ContextoJpa.declarar(entityManager, contexto);
        try {
            AgenciaJpaEntity nueva = toEntity(agencia);
            if (agencia.getAgenciaId() == null) {
                return toDomain(repository.saveAndFlush(nueva));
            }
            // Vacío: no existe o es de otra cooperativa (la base no deja verla). Se responde igual.
            AgenciaJpaEntity existente = repository
                    .buscar(agencia.getAgenciaId(), contexto.plataforma(), contexto.orgId())
                    .orElseThrow(() -> AgenciaNotFoundException.byId(agencia.getAgenciaId()));
            existente.actualizarDesde(nueva);
            return toDomain(repository.saveAndFlush(existente));
        } catch (DataAccessException e) {
            throw traducir(e, agencia);
        }
    }

    // Busca por id dentro de lo que el contexto puede ver.
    @Override
    @Transactional(readOnly = true)
    public Optional<Agencia> findById(Contexto contexto, long agenciaId) {
        ContextoJpa.declarar(entityManager, contexto);
        return repository.buscar(agenciaId, contexto.plataforma(), contexto.orgId()).map(this::toDomain);
    }

    // Lista las agencias de esa cooperativa, con o sin las inactivas.
    @Override
    @Transactional(readOnly = true)
    public List<Agencia> findAll(Contexto contexto, long orgId, boolean incluirInactivas) {
        ContextoJpa.declarar(entityManager, contexto);
        return repository.listar(orgId, contexto.plataforma(), contexto.orgId(), incluirInactivas)
                .stream().map(this::toDomain).toList();
    }

    private AgenciaJpaEntity toEntity(Agencia a) {
        return new AgenciaJpaEntity(a.getAgenciaId(), a.getOrgId(), a.getNombre(), a.getDireccion(), a.getCiudad(),
                a.getProvincia(), aDecimal(a.getLat()), aDecimal(a.getLon()), a.isActivo());
    }

    private Agencia toDomain(AgenciaJpaEntity e) {
        return Agencia.rehydrate(e.getAgenciaId(), e.getOrgId(), e.getNombre(), e.getDireccion(), e.getCiudad(),
                e.getProvincia(), aDouble(e.getLat()), aDouble(e.getLon()), e.isActivo());
    }

    private static BigDecimal aDecimal(Double valor) {
        return valor == null ? null : BigDecimal.valueOf(valor).setScale(DECIMALES, RoundingMode.HALF_UP);
    }

    private static Double aDouble(BigDecimal valor) {
        return valor == null ? null : valor.doubleValue();
    }

    /**
     * Traduce lo que rechaza la base por su SQLState: 23505 es el nombre repetido en la cooperativa
     * (uq_flota_agencia_nombre; la única unicidad que este adaptador puede violar) y P0001 es una regla del
     * trigger agencia_en_cooperativa ("raise exception"): la organización de destino no es una cooperativa.
     */
    private static RuntimeException traducir(DataAccessException e, Agencia agencia) {
        if (e.getMostSpecificCause() instanceof SQLException sql) {
            if ("23505".equals(sql.getSQLState())) {
                return AgenciaConflictException.nombreAlreadyRegistered(agencia.getNombre());
            }
            if ("P0001".equals(sql.getSQLState())) {
                String mensaje = sql.getMessage();
                mensaje = mensaje.startsWith("ERROR: ") ? mensaje.substring(7) : mensaje;
                int salto = mensaje.indexOf('\n');
                return AgenciaInvalidException.reglaDeLaBase(salto < 0 ? mensaje : mensaje.substring(0, salto));
            }
        }
        return e;
    }
}
