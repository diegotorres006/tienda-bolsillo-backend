from pydantic import BaseModel, Field


class ProveedorCategoriasUpsertRequest(BaseModel):
    categoria_ids: list[int] = Field(
        ...,
        min_length=1,
        description="IDs de categorias activas a asociar al proveedor",
    )
