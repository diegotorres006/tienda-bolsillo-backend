import unittest
from datetime import date
from types import SimpleNamespace
from unittest.mock import patch

from sqlalchemy.dialects import postgresql
from sqlalchemy.orm import Query, Session

from tdservice.app.repository.metrics_repository import get_business_metrics_por_categoria


class CategoryMetricsQueryTests(unittest.TestCase):
    def compile_query(self, query, rows):
        self.statement = str(query.statement.compile(
            dialect=postgresql.dialect(), compile_kwargs={"literal_binds": True},
        ))
        return rows

    def test_empty_category_metrics_compile_from_offers(self):
        with Session() as session, patch.object(
            Query, 'all', lambda query: self.compile_query(query, []),
        ):
            self.assertEqual(get_business_metrics_por_categoria(session, 36, None, None), [])
        self.assertIn('JOIN solicitudes', self.statement)
        self.assertIn('ofertas.proveedor_id = 36', self.statement)
        self.assertIn('COMPLETADA', self.statement)

    def test_category_metrics_keep_dates_order_and_public_values(self):
        rows = [SimpleNamespace(categoria='QA Categoría', ventas_completadas=1, ingresos_totales=57.25)]
        with Session() as session, patch.object(
            Query, 'all', lambda query: self.compile_query(query, rows),
        ):
            result = get_business_metrics_por_categoria(session, 35, date(2026, 11, 1), date(2026, 11, 9))
        self.assertEqual(result, [{'categoria': 'QA Categoría', 'ventas_completadas': 1, 'ingresos_totales': 57.25}])
        self.assertIn("ofertas.created_at >= '2026-11-01'", self.statement)
        self.assertIn("ofertas.created_at <= '2026-11-09'", self.statement)
        self.assertIn('GROUP BY', self.statement)
        self.assertIn('ORDER BY sum(transacciones.monto_total) DESC', self.statement)


if __name__ == '__main__':
    unittest.main()
