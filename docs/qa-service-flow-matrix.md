# Homologação de fluxos de serviço

O seed padrão mantém o catálogo limpo — sem reservas — para testes manuais.
Os cenários completos são executados com dados temporários e removidos ao fim,
evitando que uma reserva de teste reduza disponibilidade para a demonstração.

## Execução

```bash
cd parkhere_backend
RUN_PILOT_HTTP=1 docker compose -f ../docker-compose.yml exec -T -e RUN_PILOT_HTTP=1 api python -m unittest tests.test_pilot_http -v
RUN_SERVICE_FLOW_SMOKE=1 docker compose -f ../docker-compose.yml exec -T -e RUN_SERVICE_FLOW_SMOKE=1 api python -m unittest tests.test_service_module_flows -v
```

## Cobertura atual

| Serviço | Cenário validado | Resultado esperado |
| --- | --- | --- |
| Estacionamento | pré-reserva, pagamento, check-in, checkout, excedente, cancelamento, caixa e turno | vaga retorna disponível; valor excedente vem do servidor |
| Locação de veículos | reserva, pagamento integral, contrato, vistoria de cinco fotos, checkout | veículo muda de disponível para reservado e retorna a disponível |
| Campos e quadras | reserva por hora, pagamento, check-in e checkout simples | agenda conclui a reserva sem inspeção fotográfica |
| Turismo | reserva com afiliado, pagamento, saída, check-in de veículo com cinco fotos, QR de passageiro, itinerário e encerramento | reserva conclui e registra comissão do afiliado |

O relatório `GET /admin/platform-fees/financial-report` agrega contas a receber,
recebimentos, taxas de plataforma e repasses por parceiro e tipo de serviço.
Em módulos cujo pagamento central ainda não possui split (quadras e turismo),
o campo de taxa da plataforma fica em zero até a confirmação pelo provedor.
