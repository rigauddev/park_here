# Seeds de homologação e demonstração

Os dois pontos de entrada ficam separados para que o ambiente seja explícito:

```bash
cd parkhere_backend
python -m app.scripts.seed_homologation
python -m app.scripts.seed_demo
```

O catálogo atual é determinístico e contém os parceiros de demonstração e de
homologação. O seed de homologação inclui BP Empreendimentos, This is Morro,
Morro Experience Turismo e Elite Associações, com gestores, operadores,
unidades, taxas e funcionalidades habilitadas para teste. O seed de demo
continua usando o mesmo catálogo completo para preservar os cenários já
existentes; a separação dos comandos evita que scripts de deploy dependam do
nome interno do arquivo principal.
