import '../../data/demo_catalog.dart';
import '../../models/catalog_models.dart';
import '../../models/product.dart';
import 'api_client.dart';

/// Result wrapper distinguishing live PostgreSQL API data from explicit demo fallback.
class CatalogResult<T> {
  const CatalogResult({
    required this.data,
    required this.isDemoFallback,
    this.errorMessage,
  });

  final T data;
  final bool isDemoFallback;
  final String? errorMessage;
}

/// Product catalog repository backed by FastAPI `/api/v1/products`.
///
/// Falls back to [DemoCatalog] only on transport/network failure and explicitly
/// flags `isDemoFallback: true` so demo data is never presented as live DB results.
class ProductRepository {
  ProductRepository({ApiClient? apiClient})
      : _apiClient = apiClient ?? ApiClient();

  final ApiClient _apiClient;

  Future<CatalogResult<List<CategoryModel>>> fetchCategories() async {
    try {
      final categories = await _apiClient.getCategories();
      return CatalogResult(data: categories, isDemoFallback: false);
    } on ApiException catch (error) {
      if (!error.isNetworkError) rethrow;
      final demoCategories = DemoCatalog.categories
          .map(
            (name) => CategoryModel(
              id: 'demo-$name',
              name: name,
              slug: name.toLowerCase().replaceAll(' ', '-'),
            ),
          )
          .toList();
      return CatalogResult(
        data: demoCategories,
        isDemoFallback: true,
        errorMessage: error.message,
      );
    }
  }

  Future<CatalogResult<List<Product>>> fetchFeatured({int limit = 8}) async {
    try {
      final items = await _apiClient.getFeaturedProducts(limit: limit);
      return CatalogResult(data: items, isDemoFallback: false);
    } on ApiException catch (error) {
      if (!error.isNetworkError) rethrow;
      return CatalogResult(
        data: DemoCatalog.featured.take(limit).toList(),
        isDemoFallback: true,
        errorMessage: error.message,
      );
    }
  }

  Future<CatalogResult<ProductPage>> fetchProducts({
    int page = 1,
    int pageSize = 20,
    String? categoryId,
    String? categoryName,
    String? search,
    double? minPrice,
    double? maxPrice,
    String sortBy = 'created_at',
    String sortOrder = 'desc',
    bool? inStock,
  }) async {
    try {
      final pageData = (search != null && search.trim().isNotEmpty)
          ? await _apiClient.searchProducts(
              query: search,
              categoryId: categoryId,
              minPrice: minPrice,
              maxPrice: maxPrice,
              sortBy: sortBy,
              sortOrder: sortOrder,
              inStock: inStock,
              page: page,
              pageSize: pageSize,
            )
          : await _apiClient.getProducts(
              page: page,
              pageSize: pageSize,
              categoryId: categoryId,
              minPrice: minPrice,
              maxPrice: maxPrice,
              sortBy: sortBy,
              sortOrder: sortOrder,
              inStock: inStock,
            );
      return CatalogResult(data: pageData, isDemoFallback: false);
    } on ApiException catch (error) {
      if (!error.isNetworkError) rethrow;

      var items = DemoCatalog.search(
        search ?? '',
        category: categoryName,
      );
      if (minPrice != null) {
        items = items.where((p) => p.effectivePriceInr >= minPrice).toList();
      }
      if (maxPrice != null) {
        items = items.where((p) => p.effectivePriceInr <= maxPrice).toList();
      }
      if (inStock == true) {
        items = items.where((p) => p.isAvailable).toList();
      }
      if (sortBy == 'price') {
        items.sort(
          (a, b) => sortOrder == 'asc'
              ? a.effectivePriceInr.compareTo(b.effectivePriceInr)
              : b.effectivePriceInr.compareTo(a.effectivePriceInr),
        );
      }

      return CatalogResult(
        data: ProductPage(
          items: items,
          total: items.length,
          page: 1,
          pageSize: items.length.clamp(1, 20),
          totalPages: items.isEmpty ? 0 : 1,
        ),
        isDemoFallback: true,
        errorMessage: error.message,
      );
    }
  }

  Future<CatalogResult<Product>> fetchProductDetails(Product current) async {
    if (current.isDemoData) {
      return CatalogResult(data: current, isDemoFallback: true);
    }
    try {
      final fresh = await _apiClient.getProductDetails(current.id);
      return CatalogResult(data: fresh, isDemoFallback: false);
    } on ApiException catch (error) {
      if (!error.isNetworkError) rethrow;
      return CatalogResult(
        data: current,
        isDemoFallback: true,
        errorMessage: error.message,
      );
    }
  }
}
