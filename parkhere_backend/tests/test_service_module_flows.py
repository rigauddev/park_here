"""Opt-in end-to-end smoke tests for the non-parking service modules.

Run after the homologation seed:
``RUN_SERVICE_FLOW_SMOKE=1 python -m unittest tests.test_service_module_flows -v``.
Rows created here are removed in ``asyncTearDown`` so the manual demo data
remains clean.  Parking's equivalent HTTP flow lives in ``test_pilot_http``.
"""
import json
import os
import unittest
from datetime import datetime, timedelta, timezone

from sqlalchemy import delete, select
from sqlalchemy.ext.asyncio import async_sessionmaker, create_async_engine
from sqlalchemy.pool import NullPool

from app.core.config import settings
from app.modules.rentals.models import RentalCheckin, RentalCheckout, RentalCompany, RentalContract, RentalReservation, RentalVehicle
from app.modules.rentals.schemas.rental import CheckinCreate, CheckoutCreate, ReservationCreate as RentalReservationCreate
from app.modules.rentals.services.rental_service import RentalService
from app.modules.partners.financial_models import FinancialAccount, FinancialEntry, FinancialPayrollRecord
from app.modules.partners.router import PayrollPaymentRequest, PayrollRecordRequest, create_payroll_record, pay_payroll_record
from app.modules.sports_fields.models import SportsField, SportsFieldReservation
from app.modules.sports_fields.router import SportsPaymentInput, SportsReservationInput, checkin_reservation as sports_checkin, checkout_reservation as sports_checkout, create_reservation as sports_create, pay_reservation as sports_pay
from app.modules.tourism.models import TourismDeparture, TourismFleetItem, TourismOffer, TourismPaymentIntent, TourismReservation, TourismReservationParticipant, TourismTripStop, TourismUnit, TourismVehicleCheckin
from app.modules.tourism.router import DepartureCreate, ParticipantCheckinCreate, ReservationCreate as TourismReservationCreate, TripStopCreate, VehicleCheckinCreate, create_departure, create_reservation as tourism_create, finish_departure, register_vehicle_checkin, scan_participant_code, update_departure_position
from app.modules.users.models.user_model import User


@unittest.skipUnless(os.getenv("RUN_SERVICE_FLOW_SMOKE") == "1", "Opt-in homologation flow test")
class ServiceModuleFlows(unittest.IsolatedAsyncioTestCase):
    async def asyncSetUp(self):
        self.engine = create_async_engine(settings.DATABASE_URL, poolclass=NullPool)
        self.sessions = async_sessionmaker(self.engine, expire_on_commit=False)
        self.rental_id = self.sports_id = self.tourism_id = self.departure_id = None
        self.rental_staff_id = None
        self.payroll_id = self.payroll_entry_id = self.payroll_account_id = None
        self.rental_company_id = self.rental_company_settings = None
        self.rental_vehicle_id = self.rental_vehicle_status = None
        self.rental_staff_vehicle_id = self.rental_staff_vehicle_status = None
        async with self.sessions() as db:
            self.customer = await db.scalar(select(User).where(User.email == "cliente@parkhere.test"))
            self.rental_manager = await db.scalar(select(User).where(User.email == "gestor.locadora@servicehub.test"))
            self.sports_manager = await db.scalar(select(User).where(User.email == "gestor.esportes@servicehub.test"))
            self.tourism_manager = await db.scalar(select(User).where(User.email == "gestor.turismo@servicehub.test"))
        self.assertTrue(all((self.customer, self.rental_manager, self.sports_manager, self.tourism_manager)), "Execute o seed de homologação antes desta suíte")

    async def asyncTearDown(self):
        async with self.sessions() as db:
            if self.rental_id:
                await db.execute(delete(RentalCheckin).where(RentalCheckin.reservation_id == self.rental_id))
                await db.execute(delete(RentalCheckout).where(RentalCheckout.reservation_id == self.rental_id))
                await db.execute(delete(RentalContract).where(RentalContract.reservation_id == self.rental_id))
                await db.execute(delete(RentalReservation).where(RentalReservation.id == self.rental_id))
            if self.rental_staff_id:
                await db.execute(delete(RentalContract).where(RentalContract.reservation_id == self.rental_staff_id))
                await db.execute(delete(RentalReservation).where(RentalReservation.id == self.rental_staff_id))
            if self.sports_id:
                await db.execute(delete(SportsFieldReservation).where(SportsFieldReservation.id == self.sports_id))
            if self.tourism_id:
                await db.execute(delete(TourismTripStop).where(TourismTripStop.trip_date == self.tour_date))
                await db.execute(delete(TourismReservationParticipant).where(TourismReservationParticipant.reservation_id == self.tourism_id))
                await db.execute(delete(TourismPaymentIntent).where(TourismPaymentIntent.reservation_id == self.tourism_id))
                await db.execute(delete(TourismReservation).where(TourismReservation.id == self.tourism_id))
            if self.departure_id:
                await db.execute(delete(TourismVehicleCheckin).where(TourismVehicleCheckin.departure_id == self.departure_id))
                await db.execute(delete(TourismDeparture).where(TourismDeparture.id == self.departure_id))
            if self.payroll_id:
                payroll = await db.get(FinancialPayrollRecord, self.payroll_id)
                if payroll is not None:
                    payroll.financial_entry_id = None
                    await db.flush()
            if self.payroll_entry_id:
                await db.execute(delete(FinancialEntry).where(FinancialEntry.id == self.payroll_entry_id))
            if self.payroll_id:
                await db.execute(delete(FinancialPayrollRecord).where(FinancialPayrollRecord.id == self.payroll_id))
            if self.payroll_account_id:
                await db.execute(delete(FinancialAccount).where(FinancialAccount.id == self.payroll_account_id))
            if self.rental_company_id:
                company = await db.get(RentalCompany, self.rental_company_id)
                if company is not None:
                    company.settings_json = self.rental_company_settings
            if self.rental_vehicle_id:
                vehicle = await db.get(RentalVehicle, self.rental_vehicle_id)
                if vehicle is not None and self.rental_vehicle_status is not None:
                    vehicle.status = self.rental_vehicle_status
            if self.rental_staff_vehicle_id:
                vehicle = await db.get(RentalVehicle, self.rental_staff_vehicle_id)
                if vehicle is not None and self.rental_staff_vehicle_status is not None:
                    vehicle.status = self.rental_staff_vehicle_status
            await db.commit()
        await self.engine.dispose()

    async def test_rental_sports_and_tourism_lifecycles(self):
        start = datetime.now(timezone.utc) + timedelta(days=90)
        async with self.sessions() as db:
            company = await db.scalar(select(RentalCompany).where(RentalCompany.tenant_id == self.rental_manager.tenant_id, RentalCompany.is_active.is_(True)))
            vehicle = await db.scalar(select(RentalVehicle).where(RentalVehicle.company_id == company.id, RentalVehicle.status == "available", RentalVehicle.is_active.is_(True)))
            self.assertIsNotNone(vehicle, "A locadora demo precisa ter veículo disponível")
            self.rental_company_id = company.id
            self.rental_company_settings = company.settings_json
            self.rental_vehicle_id = vehicle.id
            self.rental_vehicle_status = vehicle.status
            company.settings_json = json.dumps({
                **company.settings,
                "reservation_fee_mode": "fixed",
                "reservation_fee_value": 123,
            })
            await db.commit()
            rental = await RentalService.create_reservation(db, RentalReservationCreate(company_id=company.id, vehicle_id=vehicle.id, start_date=start, end_date=start + timedelta(days=2), terms_accepted=True), self.customer)
            self.rental_id = rental.id
            self.assertEqual(rental.reservation_fee_amount, 123)
            paid = await RentalService.pay_reservation(db, rental.id, "pix", self.customer, "full")
            self.assertEqual((paid.status, paid.payment_status), ("pending", "method_registered"))
            # The MVP only records the selected form of payment.  Simulate the
            # future authenticated provider webhook here so the operational
            # check-in/checkout lifecycle remains independently testable.
            paid.status = "confirmed"
            paid.payment_status = "paid"
            await db.commit()
            await RentalService.checkin(db, CheckinCreate(reservation_id=rental.id, km=100, photos=["left", "right", "front", "rear", "panel"]), self.rental_manager)
            await RentalService.checkout(db, CheckoutCreate(reservation_id=rental.id, km=110, photos=["left", "right"]), self.rental_manager)

            # A partner team member can register a pre-reservation for an
            # existing client, but it must remain linked to that client and
            # cannot fabricate the customer's contract acceptance.
            staff_vehicle = await db.scalar(select(RentalVehicle).where(
                RentalVehicle.company_id == company.id,
                RentalVehicle.status == "available",
                RentalVehicle.is_active.is_(True),
                RentalVehicle.id != vehicle.id,
            ))
            self.assertIsNotNone(staff_vehicle, "A locadora demo precisa de um segundo veículo disponível")
            self.rental_staff_vehicle_id = staff_vehicle.id
            self.rental_staff_vehicle_status = staff_vehicle.status
            staff_rental = await RentalService.create_reservation(
                db,
                RentalReservationCreate(
                    company_id=company.id,
                    vehicle_id=staff_vehicle.id,
                    customer_user_id=self.customer.id,
                    start_date=start + timedelta(days=10),
                    end_date=start + timedelta(days=12),
                    terms_accepted=True,
                ),
                self.rental_manager,
            )
            self.rental_staff_id = staff_rental.id
            self.assertEqual(staff_rental.user_id, self.customer.id)
            staff_contract = await db.scalar(select(RentalContract).where(
                RentalContract.reservation_id == staff_rental.id,
            ))
            self.assertIsNone(staff_contract.customer_accepted_at)

            field = await db.scalar(select(SportsField).where(SportsField.tenant_id == self.sports_manager.tenant_id, SportsField.is_active.is_(True), SportsField.is_blocked.is_(False)))
            sports = await sports_create(SportsReservationInput(field_id=field.id, starts_at=start + timedelta(days=10), ends_at=start + timedelta(days=10, hours=2)), db, self.customer)
            self.sports_id = sports["id"]
            self.assertEqual((await sports_pay(self.sports_id, SportsPaymentInput(method="pix"), db, self.customer))["status"], "confirmed")
            await sports_checkin(self.sports_id, db, self.sports_manager)
            self.assertEqual((await sports_checkout(self.sports_id, db, self.sports_manager))["status"], "completed")

            unit = await db.scalar(select(TourismUnit).where(TourismUnit.tenant_id == self.tourism_manager.tenant_id, TourismUnit.is_active.is_(True)))
            offer = await db.scalar(select(TourismOffer).where(TourismOffer.unit_id == unit.id, TourismOffer.is_active.is_(True)))
            fleet_id = offer.fleet_id or json.loads(offer.fleet_ids or "[]")[0]
            fleet = await db.get(TourismFleetItem, fleet_id)
            departure_at = start + timedelta(days=30)
            self.tour_date = departure_at.date()
            departure = await create_departure(DepartureCreate(offer_id=offer.id, departure_at=departure_at, fleet_id=fleet.id, capacity=min(2, fleet.passenger_capacity)), db, self.tourism_manager)
            self.departure_id = departure["id"]
            tourism = await tourism_create(TourismReservationCreate(offer_id=offer.id, scheduled_date=departure_at, departure_id=self.departure_id, party_size=1, booking_mode="pay", payment_method="pix", affiliate_code="AF-VAL-001", passengers=[{"name": "Cliente Fluxo", "cpf": "52998224725", "phone": "75999990000", "email": "cliente.fluxo@example.test", "life_vest_requested": True}]), db, self.customer)
            self.tourism_id = tourism["reservation"]["id"]
            tourism_row = await db.get(TourismReservation, self.tourism_id)
            self.assertEqual(tourism_row.payment_status, "pending")
            # Simulates the future authenticated provider webhook. The public
            # endpoint must never settle a payment from a client action.
            tourism_row.status = "confirmed"
            tourism_row.payment_status = "paid"
            tourism_row.amount_paid = tourism_row.agreed_amount
            participants = (await db.scalars(select(TourismReservationParticipant).where(
                TourismReservationParticipant.reservation_id == self.tourism_id,
            ))).all()
            for item in participants:
                item.payment_status = "paid"
            await db.commit()
            await register_vehicle_checkin(self.departure_id, VehicleCheckinCreate(photo_urls=["left", "right", "front", "rear", "panel"], fuel_before_liters=80, fuel_refueled_liters=20, meter_reading=123.4), db, self.tourism_manager)
            passenger = await db.scalar(select(TourismReservationParticipant).where(TourismReservationParticipant.reservation_id == self.tourism_id))
            await scan_participant_code(self.departure_id, ParticipantCheckinCreate(participant_code=passenger.checkin_code), db, self.tourism_manager)
            await update_departure_position(self.departure_id, TripStopCreate(label="Parada de homologação", latitude=-13.36, longitude=-39.05), db, self.tourism_manager)
            self.assertEqual((await finish_departure(self.departure_id, db, self.tourism_manager))["status"], "completed")
            reservation = await db.get(TourismReservation, self.tourism_id)
            self.assertGreater(reservation.affiliate_commission_amount, 0)

            # Finance Pro: payable payroll becomes a cash-book expense exactly
            # once, only after the manager settles it.
            account = FinancialAccount(
                tenant_id=self.tourism_manager.tenant_id,
                name=f"Conta QA {self.tourism_id[:8]}",
                account_type="bank",
                opening_balance=0,
                is_active=True,
            )
            db.add(account)
            await db.commit()
            self.payroll_account_id = account.id
            payroll = await create_payroll_record(
                PayrollRecordRequest(
                    employee_name="Colaborador QA",
                    competence="2026-11",
                    gross_amount=1000,
                    discounts_amount=100,
                    due_date=datetime.now(timezone.utc),
                    account_id=account.id,
                ),
                db,
                self.tourism_manager,
            )
            self.payroll_id = payroll["id"]
            self.assertEqual(payroll["status"], "pending")
            settled = await pay_payroll_record(
                self.payroll_id,
                PayrollPaymentRequest(),
                db,
                self.tourism_manager,
            )
            self.assertEqual((settled["status"], settled["net_amount"]), ("paid", 900))
            self.payroll_entry_id = settled["financial_entry_id"]

