# Operação de passeios turísticos

A tela de operação segue o padrão visual aprovado: indicadores no topo, rota em
tempo real, itinerário, participantes e reservas do dia. O layout usa `Wrap` e
`LayoutBuilder` para manter os cartões legíveis no celular e em telas largas.

## Fluxo do operador

1. Seleciona o passeio do dia e confere embarque, paradas e desembarque.
2. Atualiza a posição da operação (a integração de geolocalização em tempo real
   permanece preparada para a próxima etapa).
3. Confere os participantes e seus QR/check-ins.
4. Registra ocorrências ou adiciona participante autorizado pelo gestor.
5. Encerra o passeio após o desembarque.

## Frota

O cadastro é um wizard responsivo com tipo de transporte (terrestre, aquático
ou aéreo), categoria, dados do veículo/embarcação, documentos, manual e
manutenção. O mesmo histórico deve ser reutilizado para alertas de revisão,
peças e comprovantes; persistência e upload serão conectados aos endpoints de
frota na próxima etapa do módulo.
