import json
from sqlalchemy import Boolean, Column, Date, DateTime, Float, ForeignKey, Integer, String, Text
from app.db.base import BaseModel


class TourismUnit(BaseModel):
    __tablename__ = "tourism_units"
    tenant_id = Column(String(36), ForeignKey("tenants.id"), nullable=False, index=True)
    parent_unit_id = Column(String(36), nullable=True, index=True)
    unit_kind = Column(String(20), nullable=False, default="branch")
    name = Column(String(160), nullable=False)
    responsible_name = Column(String(160), nullable=True)
    document_type = Column(String(10), nullable=True)
    document_number = Column(String(20), nullable=True)
    address = Column(String(240), nullable=True)
    street = Column(String(160), nullable=True)
    number = Column(String(20), nullable=True)
    neighborhood = Column(String(120), nullable=True)
    postal_code = Column(String(12), nullable=True)
    description = Column(Text, nullable=True)
    city = Column(String(120), nullable=True, index=True)
    latitude = Column(Float, nullable=True)
    longitude = Column(Float, nullable=True)
    whatsapp_phone = Column(String(30), nullable=True)
    logo_url = Column(String(500), nullable=True)
    operating_hours = Column(Text, nullable=True)
    # Método público de validação do passageiro no embarque. QR não expõe
    # dados pessoais; geolocation exige posição do aparelho no local.
    checkin_method = Column(String(20), nullable=False, default="qr", server_default="qr")
    is_active = Column(Boolean, nullable=False, default=True)
    accepts_affiliates = Column(Boolean, nullable=False, default=False)
    affiliate_commission_type = Column(String(20), nullable=False, default="percentage")
    affiliate_commission_value = Column(Float, nullable=False, default=0)
    operator_commission_type = Column(String(20), nullable=False, default="percentage")
    operator_commission_value = Column(Float, nullable=False, default=0)
    # Política comercial da reserva turística. ``none`` deixa o operador
    # informar a taxa no atendimento; os demais modos são calculados no
    # servidor e nunca confiamos em valores enviados pelo cliente.
    reservation_fee_mode = Column(String(16), nullable=False, default="none")
    reservation_fee_value = Column(Float, nullable=False, default=0)
    allow_operator_unpaid_confirmation = Column(Boolean, nullable=False, default=False)


class TourismOffer(BaseModel):
    __tablename__ = "tourism_offers"
    unit_id = Column(String(36), ForeignKey("tourism_units.id"), nullable=False, index=True)
    name = Column(String(160), nullable=False)
    offer_type = Column(String(40), nullable=False, default="passeio")
    description = Column(Text, nullable=True)
    price = Column(Float, nullable=False, default=0)
    pricing_mode = Column(String(20), nullable=False, default="per_person")
    # Oferta própria é executada pela agência; oferta parceira é vendida pela
    # agência e executada por um terceiro. Os valores são copiados para cada
    # reserva para que alterações futuras não reescrevam o histórico.
    provider_type = Column(String(20), nullable=False, default="own")
    provider_name = Column(String(160), nullable=True)
    agency_commission_per_person = Column(Float, nullable=False, default=0)
    # Commission paid to the affiliate who originated a confirmed booking.
    # It belongs to the offer (not to the approval request), so each tour can
    # have its own commercial rule while the unit-level value remains a
    # backwards-compatible default.
    affiliate_commission_type = Column(String(20), nullable=False, default="percentage")
    affiliate_commission_value = Column(Float, nullable=False, default=0)
    # Commercial breakdown used when an agency resells a partner offer. The
    # legacy ``price`` and commission fields remain compatible with existing
    # reservations; these snapshots make the cost/sale/margin explicit.
    partner_cost_per_person = Column(Float, nullable=True)
    passage_price = Column(Float, nullable=True)
    transfer_price = Column(Float, nullable=True)
    attraction_price = Column(Float, nullable=True)
    passage_qr_payload = Column(Text, nullable=True)
    duration_minutes = Column(Integer, nullable=True)
    capacity_per_day = Column(Integer, nullable=False, default=1)
    photos = Column(Text, nullable=True)
    questionnaire = Column(Text, nullable=True)
    # Modelo de roteiro configurado pelo gestor. Cada saída registra o avanço
    # em ``tourism_trip_stops`` sem alterar o roteiro publicado.
    itinerary = Column(Text, nullable=True)
    # Texto público configurável para quem já confirmou a reserva. Não inclui
    # dados internos de operação ou a taxa da plataforma.
    boarding_instructions = Column(Text, nullable=True)
    # O operador não pode reduzir preço livremente: cada passeio define o teto
    # que pode ser usado, desde que a permissão específica esteja habilitada.
    max_discount_percent = Column(Float, nullable=False, default=0)
    fleet_id = Column(String(36), ForeignKey("tourism_fleet.id"), nullable=True, index=True)
    # Lista de veículos/embarcações aptos a executar o passeio. ``fleet_id``
    # permanece como compatibilidade para os passeios antigos de veículo único.
    fleet_ids = Column(Text, nullable=True)
    fuel_liters_per_trip = Column(Float, nullable=True)
    crew_capacity = Column(Integer, nullable=True)
    reservation_fee_mode = Column(String(16), nullable=False, default="none")
    reservation_fee_value = Column(Float, nullable=False, default=0)
    is_active = Column(Boolean, nullable=False, default=True)


class TourismDeparture(BaseModel):
    """A concrete departure of an offer, optionally operated by a fleet item."""

    __tablename__ = "tourism_departures"
    unit_id = Column(String(36), ForeignKey("tourism_units.id"), nullable=False, index=True)
    offer_id = Column(String(36), ForeignKey("tourism_offers.id"), nullable=False, index=True)
    fleet_id = Column(String(36), ForeignKey("tourism_fleet.id"), nullable=True, index=True)
    operator_id = Column(String(36), ForeignKey("users.id"), nullable=True, index=True)
    departure_number = Column(String(24), nullable=True, unique=True, index=True)
    departure_at = Column(DateTime(timezone=True), nullable=False, index=True)
    capacity = Column(Integer, nullable=False, default=1)
    status = Column(String(24), nullable=False, default="open")
    notes = Column(Text, nullable=True)


class TourismReservation(BaseModel):
    __tablename__ = "tourism_reservations"
    tenant_id = Column(String(36), ForeignKey("tenants.id"), nullable=False, index=True)
    unit_id = Column(String(36), ForeignKey("tourism_units.id"), nullable=False, index=True)
    offer_id = Column(String(36), ForeignKey("tourism_offers.id"), nullable=False, index=True)
    customer_user_id = Column(String(36), ForeignKey("users.id"), nullable=True, index=True)
    scheduled_date = Column(Date, nullable=False, index=True)
    departure_id = Column(String(36), ForeignKey("tourism_departures.id"), nullable=True, index=True)
    party_size = Column(Integer, nullable=False, default=1)
    answers = Column(Text, nullable=True)
    agreed_amount = Column(Float, nullable=False, default=0)
    payment_mode = Column(String(24), nullable=True)
    payment_status = Column(String(24), nullable=False, default="pending")
    amount_paid = Column(Float, nullable=False, default=0)
    reservation_fee_amount = Column(Float, nullable=False, default=0)
    payment_proof_url = Column(String(500), nullable=True)
    status = Column(String(30), nullable=False, default="pending_whatsapp")
    whatsapp_sent_at = Column(DateTime(timezone=True), nullable=True)
    confirmed_at = Column(DateTime(timezone=True), nullable=True)
    seller_id = Column(String(36), ForeignKey("users.id"), nullable=True, index=True)
    confirmed_by_id = Column(String(36), ForeignKey("users.id"), nullable=True)
    # Número curto para comunicação com o cliente; o UUID continua sendo a chave interna.
    reservation_number = Column(String(20), nullable=True, unique=True, index=True)
    fleet_id = Column(String(36), ForeignKey("tourism_fleet.id"), nullable=True, index=True)
    fuel_liters_used = Column(Float, nullable=True)
    checkin_at = Column(DateTime(timezone=True), nullable=True)
    checkin_by_id = Column(String(36), ForeignKey("users.id"), nullable=True)
    affiliate_code = Column(String(40), nullable=True, index=True)
    affiliate_link_id = Column(String(36), nullable=True, index=True)
    affiliate_commission_amount = Column(Float, nullable=False, default=0)
    operator_commission_amount = Column(Float, nullable=False, default=0)
    provider_payout_amount = Column(Float, nullable=False, default=0)
    agency_commission_amount = Column(Float, nullable=False, default=0)
    # Valor reconhecido no financeiro da agência. Enquanto o pagamento é
    # manual/estabelecimento, o snapshot é o valor recebido. Quando o
    # provedor do app confirmar o pagamento, passa a ser a margem da agência
    # (ou a venda integral de um passeio próprio).
    financial_received_amount = Column(Float, nullable=False, default=0)
    financial_recognition_mode = Column(String(24), nullable=False, default="manual_gross")

    @property
    def answers_dict(self):
        try:
            return json.loads(self.answers or "{}")
        except json.JSONDecodeError:
            return {}


class TourismReservationParticipant(BaseModel):
    """Pessoa vinculada a uma reserva turística.

    A reserva pode receber passageiros vendidos por operadores diferentes.  A
    tabela evita que essa informação fique escondida no JSON de ``answers`` e
    permite conciliar pagamento e comissão por passageiro.
    """

    __tablename__ = "tourism_reservation_participants"
    reservation_id = Column(String(36), ForeignKey("tourism_reservations.id"), nullable=False, index=True)
    name = Column(String(160), nullable=False)
    birth_date = Column(Date, nullable=True)
    cpf = Column(String(14), nullable=True, index=True)
    phone = Column(String(30), nullable=True)
    email = Column(String(255), nullable=True)
    life_vest_requested = Column(Boolean, nullable=False, default=False)
    promotion_code = Column(String(40), nullable=True, index=True)
    payment_amount = Column(Float, nullable=False, default=0)
    payment_status = Column(String(24), nullable=False, default="pending")
    seller_id = Column(String(36), ForeignKey("users.id"), nullable=True, index=True)
    affiliate_code = Column(String(40), nullable=True, index=True)
    paid_at = Column(DateTime(timezone=True), nullable=True)
    checkin_code = Column(String(48), nullable=True, unique=True, index=True)
    # A web boarding pass uses a separate, short-lived opaque token. Only its
    # digest is persisted so an accidental database read cannot board someone.
    boarding_token_hash = Column(String(128), nullable=True, index=True)
    boarding_token_expires_at = Column(DateTime(timezone=True), nullable=True)
    boarding_sent_at = Column(DateTime(timezone=True), nullable=True)
    checked_in_at = Column(DateTime(timezone=True), nullable=True)
    checked_in_by_id = Column(String(36), ForeignKey("users.id"), nullable=True)


class TourismPaymentIntent(BaseModel):
    """Provider-neutral payment request for a tourism reservation.

    This is intentionally separate from ``payment_transactions``, whose
    foreign key is a parking reservation.  It allows tourism to keep the same
    idempotent/confirmed-by-provider contract without pretending it is a
    parking payment.
    """

    __tablename__ = "tourism_payment_intents"
    reservation_id = Column(
        String(36), ForeignKey("tourism_reservations.id"), nullable=False, index=True
    )
    tenant_id = Column(String(36), ForeignKey("tenants.id"), nullable=False, index=True)
    provider = Column(String(40), nullable=False, default="mock")
    method = Column(String(30), nullable=False)
    status = Column(String(30), nullable=False, default="requires_payment")
    amount = Column(Float, nullable=False, default=0)
    currency = Column(String(3), nullable=False, default="BRL")
    external_reference = Column(String(120), nullable=False, unique=True, index=True)
    provider_payment_id = Column(String(120), nullable=True, index=True)
    # Referência impressa/devolvida pela maquininha. Registrar a referência não
    # confirma o pagamento: somente a conciliação/webhook muda o status.
    transaction_reference = Column(String(120), nullable=True, index=True)
    qr_code = Column(Text, nullable=True)
    checkout_url = Column(String(500), nullable=True)
    proof_url = Column(String(500), nullable=True)
    confirmed_at = Column(DateTime(timezone=True), nullable=True)


class TourismFleetItem(BaseModel):
    __tablename__ = "tourism_fleet"
    tenant_id = Column(String(36), ForeignKey("tenants.id"), nullable=False, index=True)
    unit_id = Column(String(36), ForeignKey("tourism_units.id"), nullable=False, index=True)
    transport_mode = Column(String(20), nullable=False, default="aquatic")
    category = Column(String(40), nullable=False, default="boat")
    name = Column(String(160), nullable=False)
    ownership_type = Column(String(20), nullable=False, default="owned")
    partner_name = Column(String(160), nullable=True)
    partner_contact = Column(String(40), nullable=True)
    serial_number = Column(String(80), nullable=True)
    registration_number = Column(String(80), nullable=True)
    passenger_capacity = Column(Integer, nullable=False, default=1)
    crew_capacity = Column(Integer, nullable=False, default=1)
    fuel_capacity_liters = Column(Float, nullable=True)
    engine_brand = Column(String(80), nullable=True)
    engine_model = Column(String(80), nullable=True)
    manual_url = Column(String(500), nullable=True)
    document_url = Column(String(500), nullable=True)
    is_active = Column(Boolean, nullable=False, default=True)


class TourismInventoryItem(BaseModel):
    __tablename__ = "tourism_inventory_items"
    tenant_id = Column(String(36), ForeignKey("tenants.id"), nullable=False, index=True)
    unit_id = Column(String(36), ForeignKey("tourism_units.id"), nullable=False, index=True)
    name = Column(String(120), nullable=False)
    unit = Column(String(20), nullable=False, default="litro")
    quantity = Column(Float, nullable=False, default=0)
    minimum_quantity = Column(Float, nullable=False, default=0)
    is_active = Column(Boolean, nullable=False, default=True)


class TourismFuelLog(BaseModel):
    __tablename__ = "tourism_fuel_logs"
    tenant_id = Column(String(36), ForeignKey("tenants.id"), nullable=False, index=True)
    unit_id = Column(String(36), ForeignKey("tourism_units.id"), nullable=False, index=True)
    fleet_id = Column(String(36), ForeignKey("tourism_fleet.id"), nullable=False, index=True)
    reservation_id = Column(String(36), ForeignKey("tourism_reservations.id"), nullable=True, index=True)
    liters = Column(Float, nullable=False)
    cost = Column(Float, nullable=True)
    recorded_by_id = Column(String(36), ForeignKey("users.id"), nullable=False)
    notes = Column(Text, nullable=True)


class TourismTripStop(BaseModel):
    __tablename__ = "tourism_trip_stops"
    offer_id = Column(String(36), ForeignKey("tourism_offers.id"), nullable=False, index=True)
    trip_date = Column(Date, nullable=False)
    label = Column(String(160), nullable=False)
    latitude = Column(Float, nullable=True)
    longitude = Column(Float, nullable=True)
    recorded_by = Column(String(36), ForeignKey("users.id"), nullable=False)


class TourismVehicleCheckin(BaseModel):
    """Operational vehicle inspection tied to one concrete tourism departure."""

    __tablename__ = "tourism_vehicle_checkins"
    departure_id = Column(String(36), ForeignKey("tourism_departures.id"), nullable=False, unique=True, index=True)
    tenant_id = Column(String(36), ForeignKey("tenants.id"), nullable=False, index=True)
    unit_id = Column(String(36), ForeignKey("tourism_units.id"), nullable=False, index=True)
    fleet_id = Column(String(36), ForeignKey("tourism_fleet.id"), nullable=False, index=True)
    operator_id = Column(String(36), ForeignKey("users.id"), nullable=False)
    photo_urls = Column(Text, nullable=True)
    checklist = Column(Text, nullable=True)
    fuel_before_liters = Column(Float, nullable=True)
    fuel_refueled_liters = Column(Float, nullable=True)
    meter_reading = Column(Float, nullable=True)
    notes = Column(Text, nullable=True)
    checked_in_at = Column(DateTime(timezone=True), nullable=False)
    checked_out_at = Column(DateTime(timezone=True), nullable=True)


class TourismOperationIncident(BaseModel):
    __tablename__ = "tourism_operation_incidents"
    departure_id = Column(String(36), ForeignKey("tourism_departures.id"), nullable=False, index=True)
    reservation_id = Column(String(36), ForeignKey("tourism_reservations.id"), nullable=True, index=True)
    tenant_id = Column(String(36), ForeignKey("tenants.id"), nullable=False, index=True)
    reported_by_id = Column(String(36), ForeignKey("users.id"), nullable=False)
    description = Column(Text, nullable=False)
    photo_urls = Column(Text, nullable=True)
