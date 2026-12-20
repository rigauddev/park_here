from sqlalchemy import Boolean, Column, DateTime, Float, ForeignKey, Integer, String, Text, UniqueConstraint
from sqlalchemy.orm import relationship

from app.db.base import BaseModel


class ParkingConvenienceProduct(BaseModel):
    """Products sold by a parking unit, independent from reservation extras."""

    __tablename__ = "parking_convenience_products"

    # Legacy parking_id remains for backward compatibility. New service
    # modules use service_type + service_unit_id so catalogs do not depend on
    # the parking aggregate.
    parking_id = Column(String(36), ForeignKey("parkings.id"), nullable=True)
    service_type = Column(String(40), nullable=False, default="parking", index=True)
    service_unit_id = Column(String(36), nullable=True, index=True)
    category_id = Column(String(36), ForeignKey("parking_convenience_categories.id"), nullable=True)
    category = Column(String(80), nullable=False)
    subcategory = Column(String(80), nullable=True)
    name = Column(String(160), nullable=False)
    description = Column(Text, nullable=True)
    image_url = Column(String(500), nullable=True)
    price = Column(Float, nullable=False, default=0)
    barcode = Column(String(80), nullable=True, index=True)
    # Null keeps legacy products usable without stock control.
    stock_quantity = Column(Integer, nullable=True)
    is_active = Column(Boolean, nullable=False, default=True)


class ParkingConvenienceSettings(BaseModel):
    """Public menu and optional service settings for a convenience unit."""

    __tablename__ = "parking_convenience_settings"

    parking_id = Column(String(36), ForeignKey("parkings.id"), nullable=True, unique=True, index=True)
    service_type = Column(String(40), nullable=False, default="parking", index=True)
    service_unit_id = Column(String(36), nullable=True, unique=True, index=True)
    menu_enabled = Column(Boolean, nullable=False, default=False)
    cover_charge_enabled = Column(Boolean, nullable=False, default=False)
    cover_charge_required = Column(Boolean, nullable=False, default=False)
    cover_charge = Column(Float, nullable=False, default=0)
    waiter_service_enabled = Column(Boolean, nullable=False, default=False)
    waiter_service_required = Column(Boolean, nullable=False, default=False)
    waiter_service_percent = Column(Float, nullable=False, default=10)
    waiter_pix_key = Column(String(120), nullable=True)
    tips_enabled = Column(Boolean, nullable=False, default=False)
    tip_food_enabled = Column(Boolean, nullable=False, default=True)
    tip_service_enabled = Column(Boolean, nullable=False, default=True)


class ParkingConvenienceCategory(BaseModel):
    """Tenant-owned reusable category and optional subcategory for products."""

    __tablename__ = "parking_convenience_categories"
    __table_args__ = (UniqueConstraint(
        "tenant_id", "name", "subcategory", name="uq_convenience_category_tenant_name_subcategory"
    ),)

    tenant_id = Column(String(36), ForeignKey("tenants.id"), nullable=False, index=True)
    name = Column(String(80), nullable=False)
    subcategory = Column(String(80), nullable=True)
    is_active = Column(Boolean, nullable=False, default=True)


class ParkingConvenienceSale(BaseModel):
    __tablename__ = "parking_convenience_sales"

    tenant_id = Column(String(36), ForeignKey("tenants.id"), nullable=False, index=True)
    parking_id = Column(String(36), ForeignKey("parkings.id"), nullable=True, index=True)
    service_type = Column(String(40), nullable=False, default="parking", index=True)
    service_unit_id = Column(String(36), nullable=True, index=True)
    operator_id = Column(String(36), ForeignKey("users.id"), nullable=False)
    payment_method = Column(String(20), nullable=False, default="cash")
    total_amount = Column(Float, nullable=False, default=0)
    cash_received = Column(Float, nullable=True)
    change_amount = Column(Float, nullable=False, default=0)
    status = Column(String(20), nullable=False, default="completed")
    customer_cpf = Column(String(14), nullable=True)
    discount_total = Column(Float, nullable=False, default=0)
    cancelled_at = Column(DateTime, nullable=True)
    cancelled_by_id = Column(String(36), ForeignKey("users.id"), nullable=True)
    cancel_reason = Column(String(200), nullable=True)

    items = relationship("ParkingConvenienceSaleItem", back_populates="sale", cascade="all, delete-orphan")


class ParkingConvenienceSaleItem(BaseModel):
    __tablename__ = "parking_convenience_sale_items"

    sale_id = Column(String(36), ForeignKey("parking_convenience_sales.id"), nullable=False, index=True)
    product_id = Column(String(36), ForeignKey("parking_convenience_products.id"), nullable=False)
    quantity = Column(Integer, nullable=False, default=1)
    unit_price = Column(Float, nullable=False, default=0)
    total_price = Column(Float, nullable=False, default=0)
    discount_percent = Column(Float, nullable=False, default=0)
    discount_amount = Column(Float, nullable=False, default=0)

    sale = relationship("ParkingConvenienceSale", back_populates="items")
    product = relationship("ParkingConvenienceProduct")


class ParkingConvenienceOrder(BaseModel):
    """Open or paid customer tab (comanda), separate from a finalized sale."""

    __tablename__ = "parking_convenience_orders"

    tenant_id = Column(String(36), ForeignKey("tenants.id"), nullable=False, index=True)
    parking_id = Column(String(36), ForeignKey("parkings.id"), nullable=True, index=True)
    service_type = Column(String(40), nullable=False, default="parking", index=True)
    service_unit_id = Column(String(36), nullable=True, index=True)
    operator_id = Column(String(36), ForeignKey("users.id"), nullable=False)
    customer_user_id = Column(String(36), ForeignKey("users.id"), nullable=True, index=True)
    customer_name = Column(String(160), nullable=True)
    customer_cpf = Column(String(14), nullable=True, index=True)
    customer_phone = Column(String(30), nullable=True)
    table_name = Column(String(80), nullable=True)
    reservation_id = Column(String(36), nullable=True, index=True)
    status = Column(String(20), nullable=False, default="open")
    # Operational queue status is independent from the financial comanda
    # status. This lets the cashier, waiter and kitchen advance an order
    # without changing whether it is open, closed or paid.
    fulfillment_status = Column(String(20), nullable=False, default="new", index=True)
    fulfillment_rejection_reason = Column(String(240), nullable=True)
    payment_method = Column(String(20), nullable=True)
    payment_location = Column(String(20), nullable=True, default="cashier")
    subtotal = Column(Float, nullable=False, default=0)
    cover_amount = Column(Float, nullable=False, default=0)
    waiter_service_amount = Column(Float, nullable=False, default=0)
    cover_selected = Column(Boolean, nullable=False, default=False)
    waiter_service_selected = Column(Boolean, nullable=False, default=False)
    tip_amount = Column(Float, nullable=False, default=0)
    tip_food_amount = Column(Float, nullable=False, default=0)
    tip_service_amount = Column(Float, nullable=False, default=0)
    tip_reason = Column(String(120), nullable=True)
    tip_split_mode = Column(String(20), nullable=True)
    total_amount = Column(Float, nullable=False, default=0)
    cash_received = Column(Float, nullable=True)
    change_amount = Column(Float, nullable=False, default=0)
    paid_at = Column(DateTime, nullable=True)
    closed_at = Column(DateTime, nullable=True)
    closed_by_id = Column(String(36), ForeignKey("users.id"), nullable=True)
    closure_source = Column(String(20), nullable=True)
    whatsapp_sent_at = Column(DateTime, nullable=True)
    tip_food_rating = Column(Integer, nullable=True)
    tip_service_rating = Column(Integer, nullable=True)
    tip_space_rating = Column(Integer, nullable=True)

    items = relationship("ParkingConvenienceOrderItem", back_populates="order", cascade="all, delete-orphan")


class ParkingConvenienceOrderItem(BaseModel):
    __tablename__ = "parking_convenience_order_items"

    order_id = Column(String(36), ForeignKey("parking_convenience_orders.id"), nullable=False, index=True)
    product_id = Column(String(36), ForeignKey("parking_convenience_products.id"), nullable=False)
    quantity = Column(Integer, nullable=False, default=1)
    unit_price = Column(Float, nullable=False, default=0)
    total_price = Column(Float, nullable=False, default=0)
    fulfillment_status = Column(String(20), nullable=False, default="new")

    order = relationship("ParkingConvenienceOrder", back_populates="items")
    product = relationship("ParkingConvenienceProduct")
