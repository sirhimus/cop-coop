///////////////////////////////////////////////////////////////
// ini_table_loader.h
// темплейтовый класс, который загружает из ini файла 
// квадратную таблицу для элементов
///////////////////////////////////////////////////////////////

#pragma once

#include <atomic> // COOP: tablefix1-inc


//T_ITEM		-	тип элемента таблицы
//					
//T_INI_LOADER	-	тип класса CIni_IdToIndex, 
//					откуда будет браться информация размерах таблицы
//TABLE_INDEX		-	порядковый номер таблицы, нужен только в том случае
//					если мы хотим сгененрировать несколько таблиц с одинаковыми
//					T_ITEM и T_INI_LOADER


#define TEMPLATE_SPECIALIZATION		template<typename T_ITEM, typename T_INI_LOADER, u16 TABLE_INDEX >
#define CSIni_Table	CIni_Table<T_ITEM, T_INI_LOADER, TABLE_INDEX>


template<typename T_ITEM, typename T_INI_LOADER, u16 TABLE_INDEX = 0>
class CIni_Table
{
public:
			CIni_Table	();
			~CIni_Table	();

	typedef						xr_vector<T_ITEM>						ITEM_VECTOR;
	typedef						xr_vector<ITEM_VECTOR>					ITEM_TABLE;


	ITEM_TABLE&			table			();
	void				clear			();
	void				set_table_params(const char* sect, int width = -1) {table_sect = sect; table_width = width;}

private:
	ITEM_TABLE*			m_pTable;
	const char*			table_sect;
	//ширина таблицы, если -1 то таблица делается квадратной (ширина равна высоте)
	int					table_width;

	//перобразование из const char* в T_ITEM

	template <typename T_CONVERT_ITEM>
	T_ITEM convert(const char*) {
		static_assert(!std::is_same_v<T_CONVERT_ITEM, T_CONVERT_ITEM>, "Specialization for convert in CIni_Table not found");
		NODEFAULT;
	}

	template <>
		T_ITEM				convert<int>		(const char* str)
	{
		return atoi(str);
	}

	template <>
		T_ITEM				convert<float>		(const char* str)
	{
		return (float)atof(str);
	}

};

/*
TEMPLATE_SPECIALIZATION
typename CSIni_Table::ITEM_TABLE* CSIni_Table::m_pTable = NULL;

//имя секции таблицы
TEMPLATE_SPECIALIZATION
const char* CSIni_Table::table_sect = NULL;
TEMPLATE_SPECIALIZATION
int CSIni_Table::table_width = -1;
*/

TEMPLATE_SPECIALIZATION
CSIni_Table::CIni_Table	()
{
	m_pTable = NULL;
	table_sect = NULL;
	table_width = -1;
}

TEMPLATE_SPECIALIZATION
CSIni_Table::~CIni_Table	()
{
	xr_delete(m_pTable);
}

TEMPLATE_SPECIALIZATION
typename CSIni_Table::ITEM_TABLE& CSIni_Table::table	()
{
	// COOP: tablefix1 -- the table is built at the first use. The old code published the pointer BEFORE the table was filled, and a second thread that came in at the same moment (on a FreeMP client the
	// scheduler thread of CActor::shedule_Update and the map locations / HUD of the main thread both use the relation tables at the very first frame) read a half-built table: an empty row -> a null
	// pointer + 4*index -> an access violation at 0xC in RELATION_REGISTRY::GetReputationRelation. Now: a quick check without a lock; the table is built in a LOCAL variable under a lock and published whole.
	if (ITEM_TABLE* coop_ready = m_pTable)
	{
		std::atomic_thread_fence(std::memory_order_acquire);
		return *coop_ready;
	}

	static xrCriticalSection coop_table_lock; // COOP: tablefix1-lock (one per instantiation of the template = one per table)
	xrCriticalSectionGuard coop_guard(&coop_table_lock);
	if (m_pTable)
		return *m_pTable; // another thread has built it while we waited for the lock

	ITEM_TABLE* coop_tbl = new ITEM_TABLE; // COOP: tablefix1-local

	VERIFY(table_sect);
	size_t table_size = T_INI_LOADER::GetMaxIndex()+1;
	size_t cur_table_width = (table_width == -1)?table_size:(std::size_t)table_width;

	coop_tbl->resize(table_size); // COOP: tablefix1-r1

	string64 buffer;
	CInifile::Sect&	table_ini = pSettings->r_section(table_sect);

	R_ASSERT3(table_ini.Data.size() == table_size, "wrong size for table in section", table_sect);

	for (CInifile::Item it : table_ini.Data)
	{
		typename T_INI_LOADER::index_type cur_index = T_INI_LOADER::IdToIndex(it.first, std::numeric_limits<typename T_INI_LOADER::index_type>::max());

		if(std::numeric_limits<typename T_INI_LOADER::index_type>::max() == cur_index)
			Debug.fatal(DEBUG_INFO,"wrong community %s in section [%s]", it.first.c_str(), table_sect);

		(*coop_tbl)[cur_index].resize(cur_table_width); // COOP: tablefix1-r2
		for(std::size_t j=0; j<cur_table_width; j++)
		{
			(*coop_tbl)[cur_index][j] = convert<T_ITEM>(_GetItem(it.second.c_str(),(int)j,buffer)); // COOP: tablefix1-r3
		}
	}

	// COOP: tablefix1-pub -- the table is complete: the stores above must be visible before the pointer is
	std::atomic_thread_fence(std::memory_order_release);
	m_pTable = coop_tbl;
	return *coop_tbl;
}

TEMPLATE_SPECIALIZATION
void CSIni_Table::clear()
{
	xr_delete(m_pTable);
}

#undef TEMPLATE_SPECIALIZATION