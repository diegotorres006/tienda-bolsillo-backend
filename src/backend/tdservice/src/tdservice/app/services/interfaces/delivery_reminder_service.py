from abc import ABC, abstractmethod
from datetime import datetime

from sqlalchemy.orm import Session


class IDeliveryReminderService(ABC):
    @abstractmethod
    def get_runtime_config(self): ...

    @abstractmethod
    def process_due_reminders(
        self,
        db: Session,
        now: datetime | None = None,
        config=None,
    ) -> dict: ...
