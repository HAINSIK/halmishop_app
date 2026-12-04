import 'package:flutter/material.dart';

import '../models/banchan_model.dart';
import '../services/banchan_service.dart';

import 'package:image_picker/image_picker.dart';
import 'package:flutter/foundation.dart';

import '../services/api_config.dart';
// 153-12-5-7-2단계: 판매 옵션 관리 화면 연결
// 153-12-5-7-5-1단계: 기존 상품 판매 옵션 조회
import '../services/product_option_service.dart';
import 'product_option_manage_screen.dart';

import 'package:halmishop_app/utils/image_url_helper.dart';

class ProductEditScreen extends StatefulWidget {
  final Banchan product;

  const ProductEditScreen({super.key, required this.product});

  @override
  State<ProductEditScreen> createState() => _ProductEditScreenState();
}

class _ProductEditScreenState extends State<ProductEditScreen> {
  late final TextEditingController _nameController;
  late final TextEditingController _priceController;
  late final TextEditingController _descriptionController;
  // 153-4-6단계: 상품별 식품 표시정보 수정 컨트롤러
  late final TextEditingController _originInfoController;
  late final TextEditingController _shelfLifeController;
  late final TextEditingController _storageMethodController;
  late final TextEditingController _allergenInfoController;
  late final TextEditingController _foodTypeController;
  late final TextEditingController _netWeightController;
  late final TextEditingController _ingredientsController;
  late final TextEditingController _manufacturerController;

  // 153-8-5-2단계: ZIP 일괄등록용 사진폴더명 컨트롤러
  late final TextEditingController _imageFolderNameController;

  late String _selectedCategory;
  // 149-3-27단계: 상품 수정 저장 상태
  bool _isSaving = false;

  // 149-5-10단계: 상품 판매 상태
  bool _isSaleEnabled = true;
  bool _isUpdatingSaleStatus = false;

  // 153-12-5-7-5-1단계: 상품별 판매 옵션 조회 서비스
  final ProductOptionService _productOptionService = ProductOptionService();

  // 판매 옵션 조회 상태
  bool _isLoadingProductOptions = true;

  // 판매 옵션 등록 여부
  bool _hasProductOptions = false;

  // 판매 옵션 조회 오류
  String? _productOptionsError;

  // 153-12-5-7-5-4단계: 대표가격 및 내용량 직접 수정 가능 여부
  bool get _canEditPriceAndNetWeight {
    return !_isLoadingProductOptions &&
        _productOptionsError == null &&
        !_hasProductOptions;
  }

  // 149-3-32단계: 대표사진 변경 준비
  final ImagePicker _imagePicker = ImagePicker();

  // 새로 선택한 대표사진 (선택하지 않으면 기존 사진 유지)
  XFile? _selectedMainImage;

  // 149-4-3단계: 기존 상품 상세사진 목록
  List<Map<String, dynamic>> _detailImages = [];

  // 상세사진 조회 중 여부
  bool _isLoadingDetailImages = false;

  // 153-12-7-13-9-3-5-4-2단계: 관리자 상세사진 조회 서비스
  final BanchanService _detailImageService = BanchanService();

  // 상세사진 조회 실패 메시지
  String? _detailImagesError;

  // 153-12-7-13-9-3-5-5-1단계: 상세사진 관리 가능 여부
  bool get _canManageDetailImages {
    return !_isSaving && !_isLoadingDetailImages && _detailImagesError == null;
  }

  // 149-4-5단계: 새로 추가할 상세사진 목록
  final List<XFile> _selectedDetailImages = [];

  @override
  void initState() {
    super.initState();

    // 기존 상품 정보를 입력창에 자동으로 채우기
    _nameController = TextEditingController(text: widget.product.name);

    _priceController = TextEditingController(
      text: widget.product.price.toString(),
    );

    _descriptionController = TextEditingController(
      text: widget.product.description,
    );
    // 153-4-7단계: 기존 상품의 식품 표시정보 자동 불러오기
    _originInfoController = TextEditingController(
      text: widget.product.originInfo,
    );

    _shelfLifeController = TextEditingController(
      text: widget.product.shelfLife,
    );

    _storageMethodController = TextEditingController(
      text: widget.product.storageMethod,
    );

    _allergenInfoController = TextEditingController(
      text: widget.product.allergenInfo,
    );

    _foodTypeController = TextEditingController(text: widget.product.foodType);

    _netWeightController = TextEditingController(
      text: widget.product.netWeight,
    );

    _ingredientsController = TextEditingController(
      text: widget.product.ingredients,
    );

    _manufacturerController = TextEditingController(
      text: widget.product.manufacturer,
    );

    // 153-8-5-3단계: 기존 사진폴더명 자동 불러오기
    _imageFolderNameController = TextEditingController(
      text: widget.product.imageFolderName,
    );

    _selectedCategory = widget.product.category;

    // 149-5-12단계: 기존 상품의 판매 상태 불러오기
    _isSaleEnabled = widget.product.isSaleEnabled;

    // 149-4-3단계: 기존 상세사진 조회
    _loadDetailImages();

    // 153-12-5-7-5-3단계: 기존 상품 판매 옵션 자동 조회
    _loadProductOptions();
  }

  @override
  void dispose() {
    _nameController.dispose();
    _priceController.dispose();
    _descriptionController.dispose();

    // 153-4-8단계: 식품 표시정보 컨트롤러 정리
    _originInfoController.dispose();
    _shelfLifeController.dispose();
    _storageMethodController.dispose();
    _allergenInfoController.dispose();
    _foodTypeController.dispose();
    _netWeightController.dispose();
    _ingredientsController.dispose();
    _manufacturerController.dispose();

    // 153-8-5-4단계: 사진폴더명 컨트롤러 메모리 해제
    _imageFolderNameController.dispose();

    super.dispose();
  }

  // 153-12-5-8-2단계: 판매 옵션 조회 및 대표정보 자동 갱신
  Future<void> _loadProductOptions() async {
    if (!mounted) return;

    setState(() {
      _isLoadingProductOptions = true;
      _productOptionsError = null;
    });

    try {
      final options = await _productOptionService.fetchAllOptions(
        widget.product.id,
      );

      if (!mounted) return;

      // 서버에서 지정한 기본 판매 옵션 확인
      final defaultOptions = options
          .where((option) => option.isDefault && option.isSaleEnabled)
          .toList();

      // 판매 옵션이 있지만 정상적인 기본 옵션이 없는 경우
      if (options.isNotEmpty && defaultOptions.length != 1) {
        setState(() {
          _hasProductOptions = true;
          _isLoadingProductOptions = false;
          _productOptionsError = '기본 판매 옵션 정보를 확인해 주세요.';
        });
        return;
      }

      setState(() {
        _hasProductOptions = options.isNotEmpty;
        _isLoadingProductOptions = false;
        _productOptionsError = null;

        // 기본 판매 옵션의 대표가격 및 내용량 반영
        if (defaultOptions.length == 1) {
          final defaultOption = defaultOptions.first;

          _priceController.text = defaultOption.regularPrice.toString();

          _netWeightController.text = defaultOption.netWeight;
        }
      });
    } on ProductOptionException catch (e) {
      if (!mounted) return;

      setState(() {
        _isLoadingProductOptions = false;
        _productOptionsError = e.message;
      });
    } catch (_) {
      if (!mounted) return;

      setState(() {
        _isLoadingProductOptions = false;
        _productOptionsError = '판매 옵션 정보를 불러오지 못했습니다.';
      });
    }
  }

  // 153-12-7-13-9-3-5-4-2단계: 관리자 전용 상세사진 불러오기
  Future<void> _loadDetailImages() async {
    // 중복 조회 및 화면 종료 후 요청 방지
    if (!mounted || _isLoadingDetailImages) return;

    setState(() {
      _isLoadingDetailImages = true;
      _detailImagesError = null;
    });

    final images = await _detailImageService.fetchAdminProductDetailImages(
      widget.product.id,
    );

    if (!mounted) return;

    final error = _detailImageService.lastAdminDetailImageLoadError;

    setState(() {
      // 정상 조회된 경우에만 기존 사진 목록 교체
      if (error == null) {
        _detailImages = images;
      }

      // 조회 실패 시 기존 사진 목록 유지
      _detailImagesError = error;
      _isLoadingDetailImages = false;
    });
  }

  // 149-4-9-7단계: 등록된 상세사진 개별 삭제
  Future<void> _deleteDetailImage(int imageId) async {
    if (!mounted || !_canManageDetailImages) return;

    final confirmed = await showDialog<bool>(
      context: context,
      builder: (dialogContext) => AlertDialog(
        title: const Text('상세사진 삭제'),
        content: const Text(
          '이 상세사진을 삭제하시겠습니까?\n'
          '삭제하면 상품 상세화면에서 더 이상 표시되지 않습니다.',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(dialogContext, false),
            child: const Text('취소'),
          ),
          TextButton(
            onPressed: () => Navigator.pop(dialogContext, true),
            child: const Text('삭제', style: TextStyle(color: Colors.red)),
          ),
        ],
      ),
    );

    if (confirmed != true || !mounted || !_canManageDetailImages) {
      return;
    }

    setState(() {
      _isSaving = true;
    });

    final success = await BanchanService().deleteProductDetailImage(
      productId: widget.product.id,
      imageId: imageId,
    );

    if (!mounted) return;

    // 153-12-7-13-9-3-5-5-4단계:
    // 삭제 요청 결과와 관계없이 서버의 최신 목록 재조회
    await _loadDetailImages();

    if (!mounted) return;

    final reloadFailed = _detailImagesError != null;

    setState(() {
      _isSaving = false;
    });

    final String message;

    if (reloadFailed) {
      message = success
          ? '상세사진 삭제 완료. 목록을 다시 조회해 주세요.'
          : '삭제 결과를 확인할 수 없습니다. 목록을 다시 조회해 주세요.';
    } else {
      message = success
          ? '상세사진이 삭제되었습니다.'
          : '삭제 요청에 실패했습니다. 갱신된 사진 목록을 확인해 주세요.';
    }

    ScaffoldMessenger.of(context)
        .showSnackBar(SnackBar(content: Text(message)));
  }

  // 149-4-10-6단계: 상세사진 순서를 한 칸 이동
  Future<void> _moveDetailImage(int index, int direction) async {
    if (!mounted || !_canManageDetailImages) return;

    final targetIndex = index + direction;

    // 첫 번째 사진을 앞으로, 마지막 사진을 뒤로 이동하지 않도록 제한
    if (index < 0 ||
        index >= _detailImages.length ||
        targetIndex < 0 ||
        targetIndex >= _detailImages.length) {
      return;
    }

    setState(() {
      _isSaving = true;
    });

    // 현재 순서를 복사한 후 두 사진의 위치 교환
    final reorderedImages = List<Map<String, dynamic>>.from(_detailImages);

    final temp = reorderedImages[index];
    reorderedImages[index] = reorderedImages[targetIndex];
    reorderedImages[targetIndex] = temp;

    // 변경된 사진 ID 순서 추출
    final imageIds = reorderedImages
        .map((image) => image['id'] as int)
        .toList();

    // 서버에 변경된 순서 저장
    final success = await BanchanService().reorderProductDetailImages(
      productId: widget.product.id,
      imageIds: imageIds,
    );

    if (!mounted) return;

    // 153-12-7-13-9-3-5-5-4단계:
    // 순서 변경 요청 결과와 관계없이 서버의 최신 목록 재조회
    await _loadDetailImages();

    if (!mounted) return;

    final reloadFailed = _detailImagesError != null;

    setState(() {
      _isSaving = false;
    });

    final String message;

    if (reloadFailed) {
      message = success
          ? '순서 변경 완료. 목록을 다시 조회해 주세요.'
          : '순서 변경 결과를 확인할 수 없습니다. 목록을 다시 조회해 주세요.';
    } else {
      message = success
          ? '상세사진 순서가 변경되었습니다.'
          : '순서 변경 요청에 실패했습니다. 갱신된 사진 목록을 확인해 주세요.';
    }

    ScaffoldMessenger.of(context)
        .showSnackBar(SnackBar(content: Text(message)));
  }

  // 149-4-5단계: 상세사진 여러 장 선택
  Future<void> _pickDetailImages() async {
    if (!mounted || !_canManageDetailImages) return;

    try {
      final List<XFile> images = await _imagePicker.pickMultiImage(
        imageQuality: 85,
      );

      if (images.isEmpty || !mounted || !_canManageDetailImages) {
        return;
      }

      setState(() {
        final existingPaths = _selectedDetailImages
            .map((image) => image.path)
            .toSet();

        for (final image in images) {
          if (existingPaths.add(image.path)) {
            _selectedDetailImages.add(image);
          }
        }
      });

      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text('새 상세사진 ${_selectedDetailImages.length}장이 선택되었습니다.'),
        ),
      );
    } catch (e) {
      debugPrint('상세사진 선택 오류: $e');

      if (!mounted) return;

      ScaffoldMessenger.of(
        context,
      ).showSnackBar(const SnackBar(content: Text('상세사진을 선택하는 중 오류가 발생했습니다.')));
    }
  }

  // 149-3-34단계: 새로운 대표사진 선택
  Future<void> _pickMainImage() async {
    if (_isSaving) return;

    try {
      final XFile? image = await _imagePicker.pickImage(
        source: ImageSource.gallery,
        imageQuality: 85,
      );

      if (image == null || !mounted) return;

      setState(() {
        _selectedMainImage = image;
      });

      ScaffoldMessenger.of(context)
          .showSnackBar(const SnackBar(content: Text('새 대표사진이 선택되었습니다.')));
    } catch (e) {
      debugPrint('대표사진 선택 오류: $e');

      if (!mounted) return;

      ScaffoldMessenger.of(
        context,
      ).showSnackBar(const SnackBar(content: Text('사진을 선택하는 중 오류가 발생했습니다.')));
    }
  }

  // 153-12-5-7-3단계: 판매 옵션 관리 화면 이동
  Future<void> _openProductOptionManage() async {
    if (_isSaving || _isUpdatingSaleStatus) return;

    // 상품 수정 화면의 키보드 닫기
    FocusScope.of(context).unfocus();

    await Navigator.push<void>(
      context,
      MaterialPageRoute<void>(
        builder: (context) => ProductOptionManageScreen(
          productId: widget.product.id,
          productName: widget.product.name,
        ),
      ),
    );

    if (!mounted) return;

    // 153-12-5-8-3단계: 판매 옵션 관리 화면 복귀 후 최신 대표정보 갱신
    await _loadProductOptions();
  }

  // 149-3-27단계: 상품 기본 정보 저장
  Future<void> _saveProduct() async {
    if (!mounted || _isSaving) return;

    // 153-12-7-13-9-3-5-5-3단계: 상세사진 업로드 보호
    if (_selectedDetailImages.isNotEmpty && !_canManageDetailImages) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text(
            '상세사진 조회를 완료하거나 '
            '새로 선택한 상세사진을 취소한 후 저장해 주세요.',
          ),
          backgroundColor: Color(0xFFF47B08),
        ),
      );
      return;
    }

    // 153-12-5-7-6-6-3-3단계: 저장 시점의 옵션 상태 고정
    final canEditPriceAndNetWeight = _canEditPriceAndNetWeight;

    final name = _nameController.text.trim();
    final price = int.tryParse(_priceController.text.trim());
    final description = _descriptionController.text.trim();
    final netWeight = _netWeightController.text.trim();

    // 153-12-5-7-6-4단계: 상품명 필수 입력 확인
    if (name.isEmpty) {
      ScaffoldMessenger.of(context)
          .showSnackBar(const SnackBar(content: Text('상품명을 입력해 주세요.')));
      return;
    }

    // 판매 옵션이 없는 과거 상품만 가격 및 내용량 검증
    if (canEditPriceAndNetWeight) {
      if (price == null || price <= 0) {
        ScaffoldMessenger.of(
          context,
        ).showSnackBar(const SnackBar(content: Text('판매 가격은 1원 이상 입력해 주세요.')));
        return;
      }

      if (netWeight.isEmpty || netWeight.length > 100) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(content: Text('내용량을 1~100자 이내로 입력해 주세요.')),
        );
        return;
      }
    }

    if (_selectedCategory.trim().isEmpty) {
      ScaffoldMessenger.of(context)
          .showSnackBar(const SnackBar(content: Text('상품 카테고리를 선택해 주세요.')));
      return;
    }

    setState(() => _isSaving = true);

    final banchanService = BanchanService();

    // 기본값은 기존 대표사진 주소
    String imageUrl = widget.product.imageUrl;

    // 새 대표사진을 선택한 경우에만 서버 업로드
    if (_selectedMainImage != null) {
      // 152-5-4단계: 상품 ID별 대표사진 업로드
      final uploadedUrl = await banchanService.uploadProductImage(
        _selectedMainImage!,
        productId: widget.product.id,
      );

      if (!mounted) return;

      // 업로드 실패 시 상품 수정 중단
      if (uploadedUrl == null || uploadedUrl.isEmpty) {
        setState(() => _isSaving = false);

        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(content: Text('대표사진 업로드에 실패했습니다. 다시 시도해 주세요.')),
        );
        return;
      }

      imageUrl = uploadedUrl;
    }

    // 153-4-12단계: 상품 기본정보 + 식품 표시정보 저장
    final success = await banchanService.updateProduct(
      productId: widget.product.id,
      name: name,

      // 153-12-5-7-6-5단계: 판매 옵션 없는 상품만 가격 전달
      price: canEditPriceAndNetWeight ? price : null,

      category: _selectedCategory,
      description: description,
      imageUrl: imageUrl,

      // 식품 표시정보 8개
      originInfo: _originInfoController.text.trim(),
      shelfLife: _shelfLifeController.text.trim(),
      storageMethod: _storageMethodController.text.trim(),
      allergenInfo: _allergenInfoController.text.trim(),
      foodType: _foodTypeController.text.trim(),

      // 153-12-5-7-6-5단계: 판매 옵션 없는 상품만 내용량 전달
      netWeight: canEditPriceAndNetWeight ? netWeight : null,

      ingredients: _ingredientsController.text.trim(),
      manufacturer: _manufacturerController.text.trim(),

      // 153-8-6-3단계: 사진폴더명 수정 요청
      imageFolderName: _imageFolderNameController.text.trim(),
    );

    if (!mounted) return;

    if (success) {
      // 149-4-7단계: 새 상세사진 서버 업로드
      int uploadedCount = 0;

      for (final image in _selectedDetailImages) {
        final uploaded = await banchanService.uploadProductDetailImage(
          productId: widget.product.id,
          imageFile: image,
        );

        if (uploaded) {
          uploadedCount++;
        }

        if (!mounted) return;
      }

      if (!mounted) return;

      if (_selectedDetailImages.isNotEmpty) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text(
              '상품 정보 저장 완료 · 상세사진 '
              '$uploadedCount/${_selectedDetailImages.length}장 업로드',
            ),
          ),
        );
      } else {
        ScaffoldMessenger.of(context)
            .showSnackBar(const SnackBar(content: Text('상품 정보가 수정되었습니다.')));
      }

      Navigator.pop(context, true);
      return;
    } else {
      // 153-8-6-6단계: 서버 상품 수정 오류 메시지 표시
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(
            banchanService.lastUpdateProductError ??
                '상품 수정에 실패했습니다. 다시 시도해 주세요.',
          ),
          backgroundColor: Colors.red,
        ),
      );
    }
    if (mounted) {
      setState(() {
        _isSaving = false;
      });
    }
  }

  // 149-5-13단계: 상품 판매 중지 및 판매 재개
  Future<void> _changeSaleStatus(bool saleEnabled) async {
    if (_isUpdatingSaleStatus || _isSaving) {
      return;
    }

    setState(() {
      _isUpdatingSaleStatus = true;
    });

    try {
      final success = await BanchanService().updateProductSaleStatus(
        productId: widget.product.id,
        saleEnabled: saleEnabled,
      );

      if (!mounted) return;

      if (success) {
        setState(() {
          _isSaleEnabled = saleEnabled;
        });

        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text(saleEnabled ? '상품 판매가 재개되었습니다.' : '상품 판매가 중지되었습니다.'),
          ),
        );
      } else {
        ScaffoldMessenger.of(context)
            .showSnackBar(const SnackBar(content: Text('판매 상태 변경에 실패했습니다.')));
      }
    } catch (e) {
      if (!mounted) return;

      ScaffoldMessenger.of(context)
          .showSnackBar(SnackBar(content: Text('판매 상태 변경 오류: $e')));
    } finally {
      if (mounted) {
        setState(() {
          _isUpdatingSaleStatus = false;
        });
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: const Color(0xFFFFFAF2),
      appBar: AppBar(
        title: const Text('상품 정보 수정'),
        backgroundColor: const Color(0xFF1F4D3A),
        foregroundColor: Colors.white,
      ),
      body: SafeArea(
        child: SingleChildScrollView(
          padding: const EdgeInsets.all(16),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              const Text(
                '상품 기본 정보',
                style: TextStyle(fontSize: 20, fontWeight: FontWeight.bold),
              ),
              const SizedBox(height: 20),

              // 149-3-33단계: 현재 등록된 대표사진 표시
              const Text(
                '현재 상품 대표사진',
                style: TextStyle(
                  fontSize: 16,
                  fontWeight: FontWeight.bold,
                  color: Color(0xFF1F4D3A),
                ),
              ),

              const SizedBox(height: 12),

              // 153-11-9-11-6-10-2단계: 관리자 대표사진 이미지 주소 검증
              Builder(
                builder: (context) {
                  final imageUrl = getImageUrl(widget.product.imageUrl);
                  final imageUri = Uri.tryParse(imageUrl);

                  final bool hasValidImage =
                      imageUrl.isNotEmpty &&
                      imageUri != null &&
                      imageUri.path.startsWith('/images/products/');

                  if (!hasValidImage) {
                    return const SizedBox(
                      height: 180,
                      child: Center(
                        child: Text('등록된 대표사진이 없거나 경로가 올바르지 않습니다.'),
                      ),
                    );
                  }

                  return ClipRRect(
                    borderRadius: BorderRadius.circular(12),
                    child: Image.network(
                      imageUrl,
                      width: double.infinity,
                      height: 220,
                      fit: BoxFit.contain,
                      errorBuilder: (context, error, stackTrace) {
                        debugPrint('❌ 대표사진 로딩 실패');
                        debugPrint('이미지 URL: $imageUrl');
                        debugPrint('오류 내용: $error');

                        return const SizedBox(
                          height: 180,
                          child: Center(child: Text('대표사진을 불러올 수 없습니다.')),
                        );
                      },
                    ),
                  );
                },
              ),

              const SizedBox(height: 24),

              // 149-3-34단계: 대표사진 변경 버튼
              SizedBox(
                width: double.infinity,
                child: OutlinedButton.icon(
                  onPressed: _isSaving ? null : _pickMainImage,
                  icon: const Icon(Icons.add_photo_alternate_outlined),
                  label: const Text('대표사진 변경'),
                  style: OutlinedButton.styleFrom(
                    foregroundColor: const Color(0xFF1F4D3A),
                    padding: const EdgeInsets.symmetric(vertical: 14),
                    side: const BorderSide(color: Color(0xFF1F4D3A)),
                    shape: RoundedRectangleBorder(
                      borderRadius: BorderRadius.circular(12),
                    ),
                  ),
                ),
              ),

              const SizedBox(height: 16),

              // 149-3-35단계: 새 대표사진 미리보기
              if (_selectedMainImage != null) ...[
                const Text(
                  '새로 선택한 대표사진',
                  style: TextStyle(
                    fontSize: 16,
                    fontWeight: FontWeight.bold,
                    color: Color(0xFF1F4D3A),
                  ),
                ),

                const SizedBox(height: 12),

                ClipRRect(
                  borderRadius: BorderRadius.circular(12),
                  child: FutureBuilder<Uint8List>(
                    future: _selectedMainImage!.readAsBytes(),
                    builder: (context, snapshot) {
                      if (!snapshot.hasData) {
                        return const SizedBox(
                          height: 180,
                          child: Center(child: CircularProgressIndicator()),
                        );
                      }

                      return Image.memory(
                        snapshot.data!,
                        width: double.infinity,
                        height: 220,
                        fit: BoxFit.contain,
                      );
                    },
                  ),
                ),

                const SizedBox(height: 8),

                const Text(
                  '※ 상품 정보 저장 시 새 대표사진으로 변경될 예정입니다.',
                  style: TextStyle(fontSize: 12, color: Colors.black54),
                ),

                const SizedBox(height: 20),
              ],

              // 149-4-4단계: 기존 상품 상세사진 표시
              const SizedBox(height: 24),

              const Text(
                '등록된 상품 상세사진',
                style: TextStyle(
                  fontSize: 18,
                  fontWeight: FontWeight.bold,
                  color: Color(0xFF1F4D3A),
                ),
              ),

              const SizedBox(height: 12),

              // 153-12-7-13-9-3-5-4-3단계: 상세사진 조회 오류 표시
              if (!_isLoadingDetailImages && _detailImagesError != null) ...[
                Container(
                  width: double.infinity,
                  padding: const EdgeInsets.all(16),
                  decoration: BoxDecoration(
                    color: const Color(0xFFFFF0E5),
                    borderRadius: BorderRadius.circular(12),
                  ),
                  child: Column(
                    children: [
                      const Icon(
                        Icons.error_outline,
                        size: 32,
                        color: Color(0xFFF47B08),
                      ),
                      const SizedBox(height: 8),
                      Text(
                        _detailImagesError!,
                        textAlign: TextAlign.center,
                        style: const TextStyle(
                          color: Color(0xFF1F4D3A),
                          fontWeight: FontWeight.bold,
                        ),
                      ),
                      const SizedBox(height: 8),
                      if (_detailImages.isNotEmpty)
                        const Text(
                          '이전에 조회한 상세사진입니다.',
                          textAlign: TextAlign.center,
                        ),
                      const Text(
                        '정상 조회가 완료되기 전에는 '
                        '상세사진을 관리할 수 없습니다.',
                        textAlign: TextAlign.center,
                        style: TextStyle(fontSize: 12, color: Colors.black54),
                      ),
                      const SizedBox(height: 12),
                      OutlinedButton.icon(
                        onPressed: _isSaving ? null : _loadDetailImages,
                        icon: const Icon(Icons.refresh),
                        label: const Text('다시 시도'),
                        style: OutlinedButton.styleFrom(
                          foregroundColor: const Color(0xFF1F4D3A),
                        ),
                      ),
                    ],
                  ),
                ),
                const SizedBox(height: 12),
              ],

              if (_isLoadingDetailImages)
                const Center(child: CircularProgressIndicator())
              else if (_detailImages.isEmpty && _detailImagesError == null)
                const Padding(
                  padding: EdgeInsets.symmetric(vertical: 20),
                  child: Center(
                    child: Text(
                      '등록된 상세사진이 없습니다.',
                      style: TextStyle(color: Colors.black54),
                    ),
                  ),
                )
              else if (_detailImages.isNotEmpty)
                Wrap(
                  spacing: 10,
                  runSpacing: 10,
                  children: _detailImages.asMap().entries.map((entry) {
                    final index = entry.key;
                    final image = entry.value;
                    final imageUrl = image['imageUrl']?.toString() ?? '';

                    // 149-7-39단계: 상세사진 공통 이미지 URL 처리
                    final fullImageUrl = getImageUrl(imageUrl);
                    // 153-11-9-11-6-10-3단계: 상세사진 이미지 주소 검증
                    final imageUri = Uri.tryParse(fullImageUrl);

                    final bool hasValidImage =
                        fullImageUrl.isNotEmpty &&
                        imageUri != null &&
                        imageUri.path.startsWith('/images/products/');

                    return Stack(
                      children: [
                        ClipRRect(
                          borderRadius: BorderRadius.circular(10),
                          child: hasValidImage
                              ? Image.network(
                                  fullImageUrl,
                                  width: 110,
                                  height: 110,
                                  fit: BoxFit.cover,
                                  errorBuilder: (context, error, stackTrace) {
                                    debugPrint('상세사진 표시 오류: $error');

                                    return const SizedBox(
                                      width: 110,
                                      height: 110,
                                      child: Center(
                                        child: Icon(
                                          Icons.broken_image_outlined,
                                        ),
                                      ),
                                    );
                                  },
                                )
                              : const SizedBox(
                                  width: 110,
                                  height: 110,
                                  child: Center(
                                    child: Icon(Icons.broken_image_outlined),
                                  ),
                                ),
                        ),

                        // 등록된 상세사진 삭제 버튼
                        Positioned(
                          top: 2,
                          right: 2,
                          child: IconButton(
                            onPressed: !_canManageDetailImages
                                ? null
                                : () {
                                    final imageId = image['id'];
                                    if (imageId is int) {
                                      _deleteDetailImage(imageId);
                                    }
                                  },
                            icon: const Icon(Icons.cancel),
                            color: Colors.red,
                            disabledColor: Colors.grey,
                            tooltip: '상세사진 삭제',
                            padding: EdgeInsets.zero,
                            constraints: const BoxConstraints(),
                          ),
                        ),

                        // 149-4-10-7단계: 상세사진 순서 이동 버튼
                        Positioned(
                          bottom: 2,
                          left: 2,
                          right: 2,
                          child: Row(
                            mainAxisAlignment: MainAxisAlignment.spaceBetween,
                            children: [
                              // 왼쪽으로 한 칸 이동
                              Material(
                                color: Colors.white,
                                borderRadius: BorderRadius.circular(20),
                                child: IconButton(
                                  onPressed:
                                      (!_canManageDetailImages || index == 0)
                                      ? null
                                      : () => _moveDetailImage(index, -1),
                                  icon: const Icon(Icons.chevron_left),
                                  color: const Color(0xFF1F4D3A),
                                  tooltip: '왼쪽으로 이동',
                                  iconSize: 22,
                                  constraints: const BoxConstraints(
                                    minWidth: 32,
                                    minHeight: 32,
                                  ),
                                  padding: EdgeInsets.zero,
                                ),
                              ),

                              // 오른쪽으로 한 칸 이동
                              Material(
                                color: Colors.white,
                                borderRadius: BorderRadius.circular(20),
                                child: IconButton(
                                  onPressed:
                                      (!_canManageDetailImages ||
                                          index == _detailImages.length - 1)
                                      ? null
                                      : () => _moveDetailImage(index, 1),
                                  icon: const Icon(Icons.chevron_right),
                                  color: const Color(0xFF1F4D3A),
                                  tooltip: '오른쪽으로 이동',
                                  iconSize: 22,
                                  constraints: const BoxConstraints(
                                    minWidth: 32,
                                    minHeight: 32,
                                  ),
                                  padding: EdgeInsets.zero,
                                ),
                              ),
                            ],
                          ),
                        ),
                      ],
                    );
                  }).toList(),
                ),

              const SizedBox(height: 24),

              // 149-4-5단계: 상세사진 추가 버튼
              SizedBox(
                width: double.infinity,
                child: OutlinedButton.icon(
                  onPressed: _canManageDetailImages ? _pickDetailImages : null,
                  icon: const Icon(Icons.add_photo_alternate_outlined),
                  label: const Text('상세사진 추가'),
                  style: OutlinedButton.styleFrom(
                    foregroundColor: const Color(0xFF1F4D3A),
                    padding: const EdgeInsets.symmetric(vertical: 14),
                    side: const BorderSide(color: Color(0xFF1F4D3A)),
                    shape: RoundedRectangleBorder(
                      borderRadius: BorderRadius.circular(12),
                    ),
                  ),
                ),
              ),

              const SizedBox(height: 16),

              // 149-4-6단계: 새로 선택한 상세사진 미리보기
              if (_selectedDetailImages.isNotEmpty) ...[
                const Text(
                  '새로 추가할 상세사진',
                  style: TextStyle(
                    fontSize: 16,
                    fontWeight: FontWeight.bold,
                    color: Color(0xFF1F4D3A),
                  ),
                ),

                const SizedBox(height: 8),

                Text(
                  '선택한 사진 ${_selectedDetailImages.length}장',
                  style: const TextStyle(fontSize: 13, color: Colors.black54),
                ),

                const SizedBox(height: 12),

                Wrap(
                  spacing: 10,
                  runSpacing: 10,
                  children: List.generate(_selectedDetailImages.length, (
                    index,
                  ) {
                    final image = _selectedDetailImages[index];

                    return Stack(
                      children: [
                        ClipRRect(
                          borderRadius: BorderRadius.circular(10),
                          child: SizedBox(
                            width: 110,
                            height: 110,
                            child: FutureBuilder<Uint8List>(
                              future: image.readAsBytes(),
                              builder: (context, snapshot) {
                                if (!snapshot.hasData) {
                                  return const Center(
                                    child: CircularProgressIndicator(),
                                  );
                                }

                                return Image.memory(
                                  snapshot.data!,
                                  fit: BoxFit.cover,
                                );
                              },
                            ),
                          ),
                        ),

                        // 선택한 사진을 목록에서 제거
                        Positioned(
                          top: 2,
                          right: 2,
                          child: IconButton(
                            onPressed: _isSaving
                                ? null
                                : () {
                                    setState(() {
                                      _selectedDetailImages.removeAt(index);
                                    });
                                  },
                            icon: const Icon(
                              Icons.cancel,
                              color: Color.fromARGB(255, 255, 255, 255),
                            ),
                            tooltip: '선택 취소',
                            padding: EdgeInsets.zero,
                            constraints: const BoxConstraints(),
                          ),
                        ),
                      ],
                    );
                  }),
                ),

                const SizedBox(height: 12),

                const Text(
                  '※ 선택한 사진은 상품 정보 저장 시 추가될 예정입니다.',
                  style: TextStyle(fontSize: 12, color: Colors.black54),
                ),

                const SizedBox(height: 20),
              ],

              TextField(
                controller: _nameController,
                decoration: const InputDecoration(
                  labelText: '상품명',
                  border: OutlineInputBorder(),
                ),
              ),
              const SizedBox(height: 16),

              // 153-12-5-7-5-5단계: 대표 판매가격 읽기 전용 처리
              TextField(
                controller: _priceController,
                keyboardType: TextInputType.number,
                readOnly: !_canEditPriceAndNetWeight,
                decoration: InputDecoration(
                  labelText: '대표 판매가격',
                  suffixText: '원',
                  border: const OutlineInputBorder(),
                  filled: !_canEditPriceAndNetWeight,
                  fillColor: !_canEditPriceAndNetWeight
                      ? Colors.grey.shade100
                      : null,
                  prefixIcon: !_canEditPriceAndNetWeight
                      ? const Icon(Icons.lock_outline, size: 20)
                      : null,
                  helperText: _isLoadingProductOptions
                      ? '판매 옵션 정보를 확인하고 있습니다.'
                      : _productOptionsError != null
                      ? '판매 옵션 조회 실패 · 가격 수정 제한'
                      : _hasProductOptions
                      ? '판매 옵션에서 가격을 변경할 수 있습니다.'
                      : '기본 판매 옵션 생성을 위한 가격입니다.',
                  helperMaxLines: 2,
                ),
              ),

              const SizedBox(height: 12),

              // 153-12-5-7-4단계: 판매 옵션 관리 버튼
              SizedBox(
                width: double.infinity,
                child: ElevatedButton.icon(
                  onPressed: (_isSaving || _isUpdatingSaleStatus)
                      ? null
                      : _openProductOptionManage,
                  icon: const Icon(Icons.settings_outlined),
                  label: const Text(
                    '판매 옵션 관리',
                    style: TextStyle(fontSize: 15, fontWeight: FontWeight.bold),
                  ),
                  style: ElevatedButton.styleFrom(
                    backgroundColor: const Color(0xFF1F4D3A),
                    foregroundColor: Colors.white,
                    padding: const EdgeInsets.symmetric(vertical: 15),
                    shape: RoundedRectangleBorder(
                      borderRadius: BorderRadius.circular(12),
                    ),
                  ),
                ),
              ),

              const SizedBox(height: 8),

              const Text(
                '상품별 판매가격과 내용량을 관리할 수 있습니다.',
                style: TextStyle(fontSize: 12, color: Colors.black54),
              ),

              const SizedBox(height: 16),

              TextField(
                controller: _descriptionController,
                maxLines: 5,
                decoration: const InputDecoration(
                  labelText: '상품 상세 설명',
                  alignLabelWithHint: true,
                  border: OutlineInputBorder(),
                ),
              ),
              const SizedBox(height: 16),

              DropdownButtonFormField<String>(
                value: _selectedCategory,
                decoration: const InputDecoration(
                  labelText: '상품 카테고리',
                  border: OutlineInputBorder(),
                ),
                items: [
                  ...{'국·탕', '찌개·조림', '밑반찬', '김치', '기타', _selectedCategory}.map(
                    (category) => DropdownMenuItem<String>(
                      value: category,
                      child: Text(category),
                    ),
                  ),
                ],
                onChanged: (value) {
                  if (value == null) return;

                  setState(() {
                    _selectedCategory = value;
                  });
                },
              ),

              const SizedBox(height: 24),

              // 153-8-5-5단계: ZIP 사진 일괄등록 설정
              const Text(
                'ZIP 사진 일괄등록 설정',
                style: TextStyle(
                  fontSize: 20,
                  fontWeight: FontWeight.bold,
                  color: Color(0xFF1F4D3A),
                ),
              ),

              const SizedBox(height: 16),

              TextField(
                controller: _imageFolderNameController,
                enabled: !_isSaving,
                decoration: const InputDecoration(
                  labelText: '사진폴더명 (선택사항)',
                  hintText: '예: 배추김치',
                  prefixIcon: Icon(Icons.folder_outlined),
                  border: OutlineInputBorder(),
                ),
              ),

              const SizedBox(height: 8),

              const Text(
                '※ 상품 폴더를 압축할 경우 ZIP 내부의 상품 폴더명과 동일하게 입력해 주세요.\n'
                '※ 사진만 압축할 경우 ZIP 파일명(.zip 제외)과 동일하게 입력해 주세요.\n'
                '※ 사진폴더명을 변경해도 기존 등록 사진은 유지됩니다.',

                style: TextStyle(
                  fontSize: 12,
                  color: Colors.black54,
                  height: 1.5,
                ),
              ),

              const SizedBox(height: 24),

              // 153-4-9단계: 식품 표시정보 수정 입력창
              const Text(
                '식품 표시정보',
                style: TextStyle(
                  fontSize: 20,
                  fontWeight: FontWeight.bold,
                  color: Color(0xFF1F4D3A),
                ),
              ),
              const SizedBox(height: 16),

              TextField(
                controller: _foodTypeController,
                decoration: const InputDecoration(
                  labelText: '식품유형',
                  border: OutlineInputBorder(),
                ),
              ),
              const SizedBox(height: 16),

              // 153-12-5-7-5-6단계: 대표 내용량 읽기 전용 처리
              TextField(
                controller: _netWeightController,
                readOnly: !_canEditPriceAndNetWeight,
                decoration: InputDecoration(
                  labelText: '대표 내용량',
                  border: const OutlineInputBorder(),
                  filled: !_canEditPriceAndNetWeight,
                  fillColor: !_canEditPriceAndNetWeight
                      ? Colors.grey.shade100
                      : null,
                  prefixIcon: !_canEditPriceAndNetWeight
                      ? const Icon(Icons.lock_outline, size: 20)
                      : null,
                  helperText: _isLoadingProductOptions
                      ? '판매 옵션 정보를 확인하고 있습니다.'
                      : _productOptionsError != null
                      ? '판매 옵션 조회 실패 · 내용량 수정 제한'
                      : _hasProductOptions
                      ? '판매 옵션에서 내용량을 변경할 수 있습니다.'
                      : '기본 판매 옵션 생성을 위한 내용량입니다.',
                  helperMaxLines: 2,
                ),
              ),
              const SizedBox(height: 16),

              TextField(
                controller: _ingredientsController,
                maxLines: 3,
                decoration: const InputDecoration(
                  labelText: '원재료명 및 함량',
                  border: OutlineInputBorder(),
                ),
              ),
              const SizedBox(height: 16),

              TextField(
                controller: _originInfoController,
                maxLines: 3,
                decoration: const InputDecoration(
                  labelText: '원산지 정보',
                  border: OutlineInputBorder(),
                ),
              ),
              const SizedBox(height: 16),

              TextField(
                controller: _shelfLifeController,
                decoration: const InputDecoration(
                  labelText: '소비기한',
                  border: OutlineInputBorder(),
                ),
              ),
              const SizedBox(height: 16),

              TextField(
                controller: _storageMethodController,
                decoration: const InputDecoration(
                  labelText: '보관방법',
                  border: OutlineInputBorder(),
                ),
              ),
              const SizedBox(height: 16),

              TextField(
                controller: _allergenInfoController,
                maxLines: 3,
                decoration: const InputDecoration(
                  labelText: '알레르기 정보',
                  border: OutlineInputBorder(),
                ),
              ),
              const SizedBox(height: 16),

              TextField(
                controller: _manufacturerController,
                decoration: const InputDecoration(
                  labelText: '제조원 정보',
                  border: OutlineInputBorder(),
                ),
              ),
              const SizedBox(height: 24),

              // 149-5-14단계: 상품 판매 상태 관리
              Container(
                padding: const EdgeInsets.symmetric(
                  horizontal: 16,
                  vertical: 12,
                ),
                decoration: BoxDecoration(
                  color: Colors.white,
                  borderRadius: BorderRadius.circular(12),
                  border: Border.all(
                    color: const Color(0xFF1F4D3A).withValues(alpha: 0.2),
                  ),
                ),

                // 153-11-9-10-4단계: ListTile Assertion 오류 방지
                child: Material(
                  color: Colors.transparent,
                  borderRadius: BorderRadius.circular(12),
                  child: SwitchListTile(
                    contentPadding: EdgeInsets.zero,
                    title: Text(
                      _isSaleEnabled ? '판매 중' : '판매 중지',
                      style: TextStyle(
                        fontSize: 16,
                        fontWeight: FontWeight.bold,
                        color: _isSaleEnabled
                            ? const Color(0xFF1F4D3A)
                            : Colors.red,
                      ),
                    ),
                    subtitle: Text(
                      _isSaleEnabled ? '현재 판매 가능한 상품입니다.' : '현재 판매가 중지된 상품입니다.',
                      style: const TextStyle(fontSize: 12),
                    ),
                    value: _isSaleEnabled,
                    activeColor: const Color(0xFF1F4D3A),
                    onChanged: (_isUpdatingSaleStatus || _isSaving)
                        ? null
                        : (value) async {
                            final confirmed = await showDialog<bool>(
                              context: context,
                              builder: (dialogContext) => AlertDialog(
                                title: Text(value ? '상품 판매 재개' : '상품 판매 중지'),
                                content: Text(
                                  value
                                      ? '이 상품의 판매를 다시 시작하시겠습니까?'
                                      : '이 상품의 판매를 중지하시겠습니까?',
                                ),
                                actions: [
                                  TextButton(
                                    onPressed: () =>
                                        Navigator.pop(dialogContext, false),
                                    child: const Text('취소'),
                                  ),
                                  TextButton(
                                    onPressed: () =>
                                        Navigator.pop(dialogContext, true),
                                    child: const Text('확인'),
                                  ),
                                ],
                              ),
                            );

                            if (confirmed != true || !mounted) {
                              return;
                            }

                            await _changeSaleStatus(value);
                          },
                  ),
                ),
              ),

              const SizedBox(height: 24),

              // 149-3-28단계: 상품 수정 저장 버튼
              SizedBox(
                width: double.infinity,
                height: 52,
                child: ElevatedButton(
                  onPressed: _isSaving ? null : _saveProduct,
                  style: ElevatedButton.styleFrom(
                    backgroundColor: const Color(0xFF1F4D3A),
                    foregroundColor: Colors.white,
                    shape: RoundedRectangleBorder(
                      borderRadius: BorderRadius.circular(12),
                    ),
                  ),
                  child: _isSaving
                      ? const SizedBox(
                          width: 22,
                          height: 22,
                          child: CircularProgressIndicator(
                            strokeWidth: 2,
                            color: Colors.white,
                          ),
                        )
                      : const Text(
                          '상품 정보 저장',
                          style: TextStyle(
                            fontSize: 16,
                            fontWeight: FontWeight.bold,
                          ),
                        ),
                ),
              ),

              const SizedBox(height: 24),
            ],
          ),
        ),
      ),
    );
  }
}
