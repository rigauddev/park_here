from dataclasses import dataclass

from sqlalchemy import select
from sqlalchemy.ext.asyncio import AsyncSession

from app.modules.platform_fees.models import (
    PlatformFee,
    PartnerPlatformFee,
    ParkingPlatformFee,
)


@dataclass
class PlatformFeeLine:
    service_type: str
    base_amount: float
    fee_amount: float
    fee_mode: str
    fixed_amount: float
    percentage: float

    def to_dict(self) -> dict:
        return {
            "service_type": self.service_type,
            "base_amount": self.base_amount,
            "fee_amount": self.fee_amount,
            "fee_mode": self.fee_mode,
            "fixed_amount": self.fixed_amount,
            "percentage": self.percentage,
        }


class PlatformFeeService:
    @staticmethod
    async def calculate_lines(
        db: AsyncSession,
        amounts_by_service_type: dict[str, float],
        tenant_id: str | None = None,
        parking_id: str | None = None,
    ) -> list[PlatformFeeLine]:
        if not amounts_by_service_type:
            return []

        # Reservation modules historically used names such as
        # ``tourism_customer`` and ``vehicle_rental_partner``.  Those names
        # identify the accounting side, not a different tariff.  Resolve
        # them through the two canonical reservation rates while preserving
        # the original name in the snapshot for backwards compatibility.
        canonical_by_key = {
            key: (
                "reservation_customer"
                if key.endswith("_customer")
                else "reservation_partner"
                if key.endswith("_partner")
                else key
            )
            for key in amounts_by_service_type
        }
        lookup_keys = set(amounts_by_service_type) | set(canonical_by_key.values())

        result = await db.execute(
            select(PlatformFee).where(
                PlatformFee.service_type.in_(lookup_keys),
                PlatformFee.is_active.is_(True),
            )
        )
        global_fees = {fee.service_type: fee for fee in result.scalars().all()}
        partner_fees: dict[str, PlatformFee] = {}
        unit_fees: dict[str, PlatformFee] = {}

        if tenant_id is not None:
            overrides = await db.scalars(select(PartnerPlatformFee).where(
                PartnerPlatformFee.tenant_id == tenant_id,
                PartnerPlatformFee.service_type.in_(lookup_keys),
            ))
            for override in overrides.all():
                partner_fees[override.service_type] = override

        if parking_id is not None and tenant_id is not None:
            unit_overrides = await db.scalars(select(ParkingPlatformFee).where(
                ParkingPlatformFee.tenant_id == tenant_id,
                ParkingPlatformFee.parking_id == parking_id,
                ParkingPlatformFee.service_type.in_(lookup_keys),
            ))
            for override in unit_overrides.all():
                unit_fees[override.service_type] = override

        def resolve_fee(service_type: str):
            canonical = canonical_by_key[service_type]
            # Explicit partner/unit settings are intentionally more specific
            # than the global tariff.  Legacy module-specific global rows are
            # only a final fallback, so they cannot override 1%/3% defaults.
            return (
                unit_fees.get(service_type)
                or unit_fees.get(canonical)
                or partner_fees.get(service_type)
                or partner_fees.get(canonical)
                or global_fees.get(canonical)
                or global_fees.get(service_type)
            )

        return [
            _calculate_line(
                service_type,
                amount,
                # An explicit module-specific override wins over the global
                # canonical rate; otherwise all reservation modules share the
                # same 1% customer / 3% partner rule.
                resolve_fee(service_type),
            )
            for service_type, amount in amounts_by_service_type.items()
            if amount > 0
            and resolve_fee(service_type) is not None
            and resolve_fee(service_type).is_active
        ]


def _calculate_line(
    service_type: str,
    amount: float,
    fee: PlatformFee,
) -> PlatformFeeLine:
    if fee.fee_mode == "fixed":
        fee_amount = fee.fixed_amount
    elif fee.fee_mode == "percentage":
        fee_amount = amount * fee.percentage / 100
    else:
        fee_amount = fee.fixed_amount + amount * fee.percentage / 100

    fee_amount = max(fee.min_fee, fee_amount)
    if fee.max_fee is not None:
        fee_amount = min(fee.max_fee, fee_amount)

    return PlatformFeeLine(
        service_type=service_type,
        base_amount=amount,
        fee_amount=round(fee_amount, 2),
        fee_mode=fee.fee_mode,
        fixed_amount=fee.fixed_amount,
        percentage=fee.percentage,
    )
