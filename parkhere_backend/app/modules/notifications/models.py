from sqlalchemy import Boolean, Column, DateTime, ForeignKey, String, Text

from app.db.base import BaseModel


class PushDeviceToken(BaseModel):
    """A device registration used by a future FCM/APNs delivery adapter."""

    __tablename__ = "push_device_tokens"

    user_id = Column(String(36), ForeignKey("users.id"), nullable=False, index=True)
    tenant_id = Column(String(36), ForeignKey("tenants.id"), nullable=True, index=True)
    token = Column(String(512), nullable=False, unique=True, index=True)
    platform = Column(String(24), nullable=False, default="unknown")
    app_version = Column(String(40), nullable=True)
    device_label = Column(String(120), nullable=True)
    is_active = Column(Boolean, nullable=False, default=True)
    last_error = Column(Text, nullable=True)


class Notification(BaseModel):
    """Persistent in-app notification, optionally delivered through FCM."""

    __tablename__ = "notifications"

    user_id = Column(String(36), ForeignKey("users.id"), nullable=False, index=True)
    tenant_id = Column(String(36), ForeignKey("tenants.id"), nullable=True, index=True)
    title = Column(String(160), nullable=False)
    body = Column(Text, nullable=False)
    notification_type = Column(String(60), nullable=False, default="general")
    data = Column(Text, nullable=True)
    read_at = Column(DateTime(timezone=True), nullable=True)
