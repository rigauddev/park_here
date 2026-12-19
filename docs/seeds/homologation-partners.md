# Parceiros de homologação e demonstração

O seed é separado em `seed_homologation.py` e `seed_demo.py`. A homologação
usa tenants/unidades separados dos dados de demonstração; o seed não deve ser
executado contra produção.

## Catálogo de homologação

| Parceiro | Módulo principal | Localização pública |
|---|---|---|
| BP Empreendimentos | Locação de veículos | Valença/BA |
| This is Morro | Agência de turismo | Morro de São Paulo, Cairu/BA |
| Elite Associações | Campos e quadras | Valença/BA |
| Lolli Turismo | Agência de turismo adicional | Valença/BA |

Os registros de `PartnerProfile` e das unidades carregam `service_type`,
latitude/longitude e `is_map_visible`. Cada conta é uma matriz independente;
filiais só são criadas quando o gestor as cadastra. A demonstração pode conter
catálogos, reservas concluídas e vendas de conveniência, mas esses dados não
devem ser misturados ao catálogo de homologação.

Para confirmar o estado antes de uma limpeza, execute:

```bash
docker compose exec -T api python -m app.scripts.seed_homologation --help
docker compose exec -T api python -m app.scripts.seed_demo --help
```

Qualquer recriação do banco deve ser uma operação explícita e feita somente em
homologação, com backup/exportação antes da execução.
